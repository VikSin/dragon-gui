-- ============================================================
--  dragon-gui/dgui_input.lua
--  on_input handler for all widget interactions.
--
--  PRIORITY MODEL
--  ────────────────────────
--  Sliders have the HIGHEST touch priority.  The moment a press
--  lands on a slider track or thumb:
--    • inst._active_slider is set to that slider's id
--    • ALL scrollview candidates are discarded immediately
--    • every subsequent move / released tick goes only to that
--      slider and returns true — nothing else runs
--
--  Scrollview is second priority.  It can only ARM when no slider
--  was hit on the same press.  If the pointer drifts more than
--  SCROLL_DRAG_THRESHOLD virtual-px vertically the scrollview wins
--  and blocks buttons, checkboxes, accordion, etc.
--
--  Everything else (buttons, checkbox, radio, accordion,
--  buttongroup) is third priority.
--
--  MOUSE WHEEL
--  ────────────
--  scroll_up / scroll_down are handled before touch and routed to
--  the topmost scrollview containing the pointer.
--
--  TWO-SLIDER SAFETY
--  ──────────────────
--  inst._active_slider is a single-owner id string.  Only the
--  slider whose id matches runs its update block; all others are
--  skipped.  On released the owner is cleared.  This eliminates
--  the "two thumbs move" bug caused by stale st.dragging flags.
-- ============================================================

local H   = require("dragon-gui.dgui_helpers")
local A   = require("dragon-gui.dgui_anim")
local RF  = require("dragon-gui.dgui_reflow")
local TV  = require("dragon-gui.dgui_tabview")
local HDR = require("dragon-gui.dgui_header")
local TA  = require("dragon-gui.dgui_textarea")
local mk  = H.mk_color
local dim = H.dim_color
local fb  = H.try_flipbook
local vis = H.is_node_visible

local INPUT = {}

local TOUCH               = hash("touch")
local SCROLL_UP           = hash("scroll_up")
local SCROLL_DOWN         = hash("scroll_down")
local TAB_DRAG_THRESHOLD  = 6    -- virtual-px before tab strip scrolls
local SCROLL_DRAG_THRESHOLD = 10 -- virtual-px before scrollview wins

-- ── Mouse wheel ───────────────────────────────────────────────
local function handle_wheel(inst, action_id, ax, ay)
    local delta = (action_id == SCROLL_UP) and 1 or -1
    local speed = inst.theme.wheel_speed or 80

    if TA.on_wheel(inst, delta, speed, ax, ay) then return true end

    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "scrollview" then
            local st = entry.state
            if st.max_scroll > 0
            and vis(st.clip_node)
            and gui.pick_node(st.clip_node, ax, ay) then
                st.scroll_y = math.max(0, math.min(st.max_scroll,
                    st.scroll_y - delta * speed))
                RF.sv_apply_scroll(st)
                if inst._global_on_change then
                    inst._global_on_change(id, "scrollview", st.scroll_y)
                end
                return true
            end
        end
    end
    return false
end

-- ── Slider move update (shared by press+move path) ────────────
-- Works entirely in true screen pixels:
--   action.screen_x  and  gui.get_screen_position()  share one coordinate
--   space, and the track's real on-screen span is measured with an invisible
--   edge marker (child of the track at its far end).  So it is independent of
--   parent scale, panel scale, window size and display-projection zoom.
-- (Mixing action.x — adjusted design units — with node units was what made
--  the thumb overshoot the pointer more and more towards the high end.)
local function slider_pointer_x(action)
    return action.screen_x or action.x
end

local function update_slider(entry, id, action, inst)
    local st    = entry.state
    local track = entry.node
    local left  = gui.get_screen_position(track)
    local right = gui.get_screen_position(st.edge_marker)
    local span  = right.x - left.x
    if span == 0 then span = 1 end

    local px      = slider_pointer_x(action) - (st.drag_offset_px or 0)
    local new_pct = math.max(0, math.min(1, (px - left.x) / span))
    local new_val = st.min + new_pct * (st.max - st.min)
    if st.step > 0 then
        new_val = st.min + math.floor((new_val - st.min) / st.step + 0.5) * st.step
        new_pct = (st.max > st.min) and (new_val - st.min) / (st.max - st.min) or 0
    end
    local tsz = gui.get_size(track)
    gui.set_size(st.fill_node, vmath.vector3(tsz.x * new_pct, tsz.y, 0))
    gui.set_position(st.thumb_node,
        vmath.vector3(tsz.x * new_pct, gui.get_position(st.thumb_node).y, 0))
    if st.val_node then
        gui.set_text(st.val_node, tostring(math.floor(new_val)))
    end
    if new_val ~= st.value then
        st.value = new_val; st.pct = new_pct
        if entry.schema.on_change then entry.schema.on_change(id, new_val) end
        if inst._global_on_change then
            inst._global_on_change(id, "slider", new_val)
        end
    end
end

-- ── Main on_input ─────────────────────────────────────────────
function INPUT.on_input(inst, action_id, action)
    -- Desktop: mouse MOVEMENT arrives with action_id == nil (just x/y/dx/dy).
    -- While a drag gesture owns the pointer, treat it as a touch-move tick.
    if action_id == nil and action and action.x
    and (inst._active_slider or inst._active_ta or inst._active_sv) then
        action_id = TOUCH
    end

    -- Text / key actions have no x,y — route them before any coordinate math.
    if action_id ~= TOUCH and action_id ~= SCROLL_UP and action_id ~= SCROLL_DOWN then
        return TA.on_key(inst, action_id, action)
    end

    -- Coordinate conversion:
    --   ax/ay   = raw window pixels   → passed to gui.pick_node
    --   gax/gay = virtual GUI units   → used for all distance math
    local scale_x = (inst._window_w > 0) and (inst._gui_w / inst._window_w) or 1
    local scale_y = (inst._window_h > 0) and (inst._gui_h / inst._window_h) or 1
    local ax  = action.x
    local ay  = action.y
    local gax = ax * scale_x
    local gay = ay * scale_y

    -- ── Mouse wheel ───────────────────────────────────────────
    if action_id == SCROLL_UP or action_id == SCROLL_DOWN then
        return handle_wheel(inst, action_id, ax, ay)
    end

    if action_id ~= TOUCH then return false end

    local consumed = false

    -- ════════════════════════════════════════════════════════════
    --  1. HEADER
    -- ════════════════════════════════════════════════════════════
    if HDR.on_input(inst, ax, ay, gax, gay, action) then return true end

    -- ════════════════════════════════════════════════════════════
    --  2. TABVIEW strip
    -- ════════════════════════════════════════════════════════════
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "tabview" then
            if TV.handle_input(inst, id, entry, ax, ay, gax, gay, action) then
                consumed = true
                break   -- a callback may add/remove tabs; don't keep iterating
            end
        end
    end
    if consumed then return true end

    -- ════════════════════════════════════════════════════════════
    --  2b. TEXTAREA (focus / drag-scroll / blur)
    -- ════════════════════════════════════════════════════════════
    if TA.on_touch(inst, ax, ay, gax, gay, action) then return true end



    -- ════════════════════════════════════════════════════════════
    --  PRIORITY GATE — SLIDER (highest touch priority)
    --
    --  Phase 1 (pressed): scan for a slider hit BEFORE arming any
    --  scrollview.  If found: set _active_slider, record offset,
    --  discard all sv candidates, return true immediately.
    --
    --  Phase 2 (move/released): if _active_slider is set, route
    --  exclusively to that slider and return true.  Nothing else
    --  runs.  On released, clear ownership and clean up all slider
    --  dragging flags to prevent stale state.
    -- ════════════════════════════════════════════════════════════

    -- Phase 2: active slider owns all move/released ticks
    if inst._active_slider then
        local owned_entry = inst._nodes[inst._active_slider]
        if owned_entry then
            local st = owned_entry.state
            if action.released then
                -- Release ownership; clear ALL slider dragging flags (safety net)
                for _, e in pairs(inst._nodes) do
                    if e.widget_type == "slider" then
                        e.state.dragging = false
                    end
                end
                inst._active_slider = nil
                -- fb(owned_entry.state.thumb_node, owned_entry.state.idle_texture)
                A.thumb_release(owned_entry.state.thumb_node)
            else
                update_slider(owned_entry, inst._active_slider, action, inst)
            end
        else
            inst._active_slider = nil  -- entry was deleted
        end
        return true  -- always consume while a slider owns the touch
    end

    -- Phase 1: on pressed, check for slider hit before anything else
    if action.pressed then
        for id, entry in pairs(inst._nodes) do
            if entry.widget_type == "slider" then
                local st    = entry.state
                local track = entry.node
                if vis(track) then
                    local on_thumb = gui.pick_node(st.thumb_node, ax, ay)
                    local hit = on_thumb or gui.pick_node(track, ax, ay)
                    if hit then
                        -- Claim exclusive ownership
                        inst._active_slider = id
                        st.dragging = true
                        -- grabbing the thumb keeps its offset under the pointer;
                        -- pressing the bare track makes the thumb jump there
                        local ts = gui.get_screen_position(st.thumb_node)
                        st.drag_offset_px = on_thumb and (slider_pointer_x(action) - ts.x) or 0
                        fb(st.thumb_node, st.pressed_texture)
                        A.thumb_grab(st.thumb_node)
                        update_slider(entry, id, action, inst)
                        -- Discard any scroll candidates armed this tick
                        inst._active_sv     = nil
                        inst._sv_candidates = {}
                        return true  -- consume immediately, skip everything else
                    end
                end
            end
        end
    end

    -- ════════════════════════════════════════════════════════════
    --  SCROLLVIEW PRIORITY TRACKING
    --  Only arms when no slider was hit this press.
    -- ════════════════════════════════════════════════════════════
    if action.pressed then
        inst._active_sv     = nil
        inst._sv_candidates = {}
        for id, entry in pairs(inst._nodes) do
            if entry.widget_type == "scrollview" then
                local st = entry.state
                if vis(st.clip_node) and gui.pick_node(st.clip_node, ax, ay) then
                    st.dragging          = true
                    st.drag_start_y      = ay
                    st.drag_start_scroll = st.scroll_y
                    table.insert(inst._sv_candidates, { id = id, entry = entry })
                end
            end
        end
    end

    -- Promote candidate → active scrollview once vertical threshold crossed
    if not inst._active_sv and inst._sv_candidates and #inst._sv_candidates > 0 then
        local cand   = inst._sv_candidates[1]
        local dy_gui = math.abs(gay - cand.entry.state.drag_start_y * scale_y)
        if dy_gui > SCROLL_DRAG_THRESHOLD then
            inst._active_sv = cand
        end
    end

    -- Active scrollview owns all subsequent move/released ticks
    if inst._active_sv then
        local sv_id    = inst._active_sv.id
        local sv_entry = inst._active_sv.entry
        local st       = sv_entry.state
        if action.released then
            st.dragging         = false
            inst._active_sv     = nil
            inst._sv_candidates = {}
        else
            local delta = ay - st.drag_start_y
            st.scroll_y = math.max(0, math.min(st.max_scroll,
                st.drag_start_scroll + delta))
            RF.sv_apply_scroll(st)
            if inst._global_on_change then
                inst._global_on_change(sv_id, "scrollview", st.scroll_y)
            end
        end
        return true
    end

    -- Clean up sv candidates on release when threshold was never crossed
    if action.released then
        if inst._sv_candidates then
            for _, c in ipairs(inst._sv_candidates) do
                c.entry.state.dragging = false
            end
        end
        inst._sv_candidates = {}
        inst._active_sv     = nil
    end



    -- ════════════════════════════════════════════════════════════
    --  4. BUTTONGROUP
    -- ════════════════════════════════════════════════════════════
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "buttongroup" and vis(entry.node) then
            local st = entry.state
            for _, bn in ipairs(st.btn_nodes) do
                if gui.pick_node(bn.node, ax, ay) then
                    if action.pressed then
                        A.press_down(bn.node, inst.theme)
                        consumed = true
                    elseif action.released then
                        A.press_up(bn.node, inst.theme)
                        if bn.value ~= st.selected then
                            local tc = inst.theme
                            for _, obn in ipairs(st.btn_nodes) do
                                local is_s = (obn.value == bn.value)
                                gui.animate(obn.node, "color",
                                    mk(is_s and (st._custom_color or inst.theme.btngroup_sel) or inst.theme.btngroup_idle),
                                    gui.EASING_OUTQUAD, 0.1, 0)
                                gui.animate(obn.lbl, "color",
                                    mk(is_s and tc.btngroup_sel_fg or tc.btngroup_idle_fg),
                                    gui.EASING_OUTQUAD, 0.1, 0)
                                if obn.opt_texture then     fb(obn.node, obn.opt_texture)
                                elseif is_s then            fb(obn.node, obn.sel_texture)
                                else                        fb(obn.node, obn.idle_texture) end
                            end
                            st.selected = bn.value
                            if entry.schema.on_change then
                                entry.schema.on_change(id, bn.value)
                            end
                            if inst._global_on_change then
                                inst._global_on_change(id, "buttongroup", bn.value)
                            end
                        end
                        consumed = true

                    end
                end
            end
        end
    end
    if consumed then return true end

    -- ════════════════════════════════════════════════════════════
    --  5. CHECKBOX
    -- ════════════════════════════════════════════════════════════
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "checkbox" and vis(entry.node) then
            local st      = entry.state
            local lbl_hit = false
            local ok, lbl_node = pcall(gui.get_node, id .. "_lbl")
            if ok then lbl_hit = gui.pick_node(lbl_node, ax, ay) end

            if gui.pick_node(entry.node, ax, ay) or lbl_hit then
                if action.pressed then
                    st.pressed = true
                    A.press_down(st.box, inst.theme)
                    consumed = true
                elseif action.released and st.pressed then
                    st.pressed  = false
                    st.checked  = not st.checked
                    A.press_up(st.box, inst.theme)
                    gui.animate(st.box, "color",
                        mk(st.checked and (st._custom_color or inst.theme.check_bg_on) or inst.theme.check_bg),
                        gui.EASING_OUTQUAD, 0.12, 0)
                    gui.set_enabled(st.mark, st.checked)
                    if entry.schema.on_change then entry.schema.on_change(id, st.checked) end
                    if inst._global_on_change then
                        inst._global_on_change(id, "checkbox", st.checked)
                    end
                    consumed = true
                end
            elseif action.released then
                st.pressed = false
            end
        end
    end
    if consumed then return true end

    -- ════════════════════════════════════════════════════════════
    --  6. RADIO
    -- ════════════════════════════════════════════════════════════
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "radio" then
            local st = entry.state
            for _, item in ipairs(st.item_nodes) do
                if vis(item.outer) and vis(item.lbl) then
                    local hit = gui.pick_node(item.outer, ax, ay)
                    or gui.pick_node(item.lbl,   ax, ay)
                    if hit then
                        if action.pressed then
                            item.pressed = true
                            A.press_down(item.outer, inst.theme)
                            consumed = true
                        elseif action.released and item.pressed then
                            item.pressed = false
                            A.press_up(item.outer, inst.theme)
                            if item.value ~= st.selected then
                                st.selected = item.value
                                local tc = inst.theme
                                for _, oitem in ipairs(st.item_nodes) do
                                    local is_s = (oitem.value == item.value)
                                    gui.animate(oitem.ring, "color",
                                        mk(is_s and (st._custom_color or inst.theme.primary) or inst.theme.check_bg),
                                        gui.EASING_OUTQUAD, 0.12, 0)
                                    gui.set_enabled(oitem.dot, is_s)
                                end
                                if entry.schema.on_change then
                                    entry.schema.on_change(id, item.value)
                                end
                                if inst._global_on_change then
                                    inst._global_on_change(id, "radio", item.value)
                                end
                            end
                            consumed = true
                        end
                    elseif action.released then
                        item.pressed = false
                    end
                end
            end
        end
    end
    if consumed then return true end

    -- ════════════════════════════════════════════════════════════
    --  8. BUTTONS
    -- ════════════════════════════════════════════════════════════
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "button" then
            local st = entry.state
            if not st.disabled and vis(entry.node) then
                local hit = gui.pick_node(entry.node, ax, ay)
                if action.pressed and hit then
                    st.pressed = true
                    if st.pressed_texture then
                        fb(entry.node, st.pressed_texture)
                    else
                        A.press_down(entry.node, inst.theme)
                        gui.animate(entry.node, "color",
                            dim(entry.schema.color or inst.theme.primary, 0.78),
                            gui.EASING_LINEAR, 0.06, 0)
                    end
                    consumed = true
                elseif action.released then
                    if st.pressed then
                        st.pressed = false
                        if st.idle_texture then
                            fb(entry.node, st.idle_texture)
                        else
                            A.press_up(entry.node, inst.theme)
                            gui.animate(entry.node, "color", st.orig_color,
                                gui.EASING_LINEAR, 0.1, 0)
                        end
                        if hit and entry.schema.on_click then
                            entry.schema.on_click(id, entry.schema)
                        end
                        consumed = true
                    end
                end
            end
        end
    end
    if consumed then return true end

    -- ════════════════════════════════════════════════════════════
    --  3. ACCORDION
    -- ════════════════════════════════════════════════════════════
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "accordion" then
            local st = entry.state
            for sec_id, sec in pairs(st.sections) do
                if vis(sec.bar) and gui.pick_node(sec.bar, ax, ay) then
                    if action.pressed then
                        sec.pressed = true
                        consumed    = true
                    elseif action.released and sec.pressed then
                        sec.pressed  = false
                        local new_state = not sec.is_open

                        for _, other_sec in pairs(st.sections) do
                            other_sec.is_open = false
                            gui.set_enabled(other_sec.content, false)
                            gui.set_text(other_sec.arrow, ">")
                            gui.set_color(other_sec.bar, mk(inst.theme.accordion_bg))
                            fb(other_sec.bar, other_sec.bar_idle_texture)
                        end

                        sec.is_open = new_state
                        gui.set_enabled(sec.content, sec.is_open)
                        gui.set_text(sec.arrow, sec.is_open and "v" or ">")
                        gui.animate(sec.bar, "color",
                            mk(sec.is_open
                                and (st._custom_color or inst.theme.accordion_bg_open)
                                or  inst.theme.accordion_bg),
                            gui.EASING_OUTQUAD, 0.12, 0)
                        fb(sec.bar, sec.is_open
                            and sec.bar_open_texture
                            or  sec.bar_idle_texture)

                        st.active_section = sec.is_open and sec_id or nil

                        RF.accordion_relayout(entry)

                        -- Walk up the container chain, reflowing at each level
                        local current_id = id
                        for _ = 1, 8 do  -- max depth guard
                            local ctype, cid, centry, sec_id =
                                RF.find_parent_container(inst, current_id)
                            if not ctype then break end

                            if ctype == "scrollview" then
                                RF.sv_reflow(inst, centry); break
                            elseif ctype == "vstack" then
                                RF.vstack_reflow(inst, centry); current_id = cid
                            elseif ctype == "hstack" then
                                RF.hstack_reflow(inst, centry); current_id = cid
                            elseif ctype == "accordion" then
                                RF.accordion_section_reflow(inst, centry, sec_id); break
                            else
                                break
                            end
                        end

                        if entry.schema.on_toggle then
                            entry.schema.on_toggle(sec_id, sec.is_open)
                        end
                        if sec.is_open and entry.schema.on_section_change then
                            entry.schema.on_section_change(sec_id)
                        end
                        if inst._global_on_change then
                            inst._global_on_change(id, "accordion", st.active_section)
                        end
                        consumed = true
                    end
                elseif action.released then
                    sec.pressed = false
                end
            end
        end
    end
    if consumed then return true end

    -- ════════════════════════════════════════════════════════════
    --  7. SCROLLVIEW fallback drag
    --  Handles slow drags that never crossed the threshold but the
    --  candidate was armed.  Cleans up on released.
    -- ════════════════════════════════════════════════════════════
    for _, entry in pairs(inst._nodes) do
        if entry.widget_type == "scrollview" then
            local st = entry.state
            if st.dragging then
                consumed = true
                if action.released then
                    st.dragging = false
                else
                    local delta = ay - st.drag_start_y
                    st.scroll_y = math.max(0, math.min(st.max_scroll,
                        st.drag_start_scroll + delta))
                    RF.sv_apply_scroll(st)
                end
            end
        end
    end

    return consumed
end

return INPUT