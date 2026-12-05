-- ============================================================
--  dragon-gui/dgui.lua  —  Defold Runtime GUI Library  v1.0.0
--  Entry point: wires all sub-modules into a single instance.
--
--  Module map
--  ──────────
--  dgui_helpers    primitive math / colour / node utilities
--  dgui_theme      default theme table
--  dgui_anim       press / tap / thumb animations
--  dgui_reflow     sv_reflow, vstack_reflow, hstack_reflow,
--                  accordion_relayout, accordion_section_reflow,
--                  find_parent_container, sv_apply_scroll
--  dgui_header     header bar build + drag/button input
--  dgui_layouts    vstack, hstack builders
--  dgui_scrollview scrollview builder
--  dgui_accordion  accordion builder
--  dgui_tabview    tabview builder + select_tab / apply_strip_scroll
--  dgui_widgets    label, button, slider, checkbox, radio,
--                  buttongroup builders
--  dgui_value_api  get_value, get_values, set_value, on_change,
--                  legacy get / set
--  dgui_input      on_input (touch + mouse wheel)
--
--  Usage
--  ─────
--  local dgui = require("dragon-gui.dgui")
--  self.ui = dgui.new(self, "panel_node_id", { ... options ... })
--  self.ui:add({ type="tabview", ... })
--  function on_input(self, action_id, action)
--      self.ui:on_input(action_id, action)
--  end
-- ============================================================

local H   = require("dragon-gui.dgui_helpers")
local DEF_THEME = require("dragon-gui.dgui_theme")
local RF  = require("dragon-gui.dgui_reflow")
local HDR = require("dragon-gui.dgui_header")
local LAY = require("dragon-gui.dgui_layouts")
local SV  = require("dragon-gui.dgui_scrollview")
local AC  = require("dragon-gui.dgui_accordion")
local TV  = require("dragon-gui.dgui_tabview")
local W   = require("dragon-gui.dgui_widgets")
local VA  = require("dragon-gui.dgui_value_api")
local INP = require("dragon-gui.dgui_input")
local CA = require("dragon-gui.dgui_color_api")
local TA = require("dragon-gui.dgui_textarea")
local IC = require("dragon-gui.dgui_icon")
local TX = require("dragon-gui.dgui_text")

local v3 = H.v3
local v4 = H.v4
local mk = H.mk_color

-- ── Instance metatable ────────────────────────────────────────
local M = {}
M.__index = M

-- ── Position snap constants (public) ─────────────────────────
M.POS = {
    TOP_LEFT   = "top_left",   TOP_CENTER  = "top_center",   TOP_RIGHT  = "top_right",
    MID_LEFT   = "mid_left",   CENTER      = "center",        MID_RIGHT  = "mid_right",
    BOT_LEFT   = "bot_left",   BOT_CENTER  = "bot_center",   BOT_RIGHT  = "bot_right",
}

-- ════════════════════════════════════════════════════════════════
--  BUILDER DISPATCH TABLE
--  Maps schema.type → builder function.
--  Each builder receives (schema, inst, parent_node) and returns
--  { w, h }.
-- ════════════════════════════════════════════════════════════════
local BUILDERS = {
    vstack      = function(s, i, pn) return LAY.vstack(i, s, pn) end,
    hstack      = function(s, i, pn) return LAY.hstack(i, s, pn) end,
    label       = function(s, i, pn) return W.label(i, s, pn) end,
    button      = function(s, i, pn) return W.button(i, s, pn) end,
    slider      = function(s, i, pn) return W.slider(i, s, pn) end,
    checkbox    = function(s, i, pn) return W.checkbox(i, s, pn) end,
    radio       = function(s, i, pn) return W.radio(i, s, pn) end,
    buttongroup = function(s, i, pn) return W.buttongroup(i, s, pn) end,
    scrollview  = function(s, i, pn) return SV.build(i, s, pn) end,
    tabview     = function(s, i, pn) return TV.build(i, s, pn) end,
    accordion   = function(s, i, pn) return AC.build(i, s, pn) end,
    textarea    = function(s, i, pn) return TA.build(i, s, pn) end,
}

-- ════════════════════════════════════════════════════════════════
--  CONSTRUCTOR
-- ════════════════════════════════════════════════════════════════
function M.new(self_ref, root_id, options)
    assert(root_id, "[dgui] root_id is required")
    options = options or {}

    local inst = setmetatable({}, M)
    inst._self   = self_ref
    inst._root   = gui.get_node(root_id)
    inst._nodes  = {}          -- { [id] = { node, widget_type, schema, state, size, visible } }
    inst._seq    = 0           -- auto-id counter
    inst._global_on_change = nil
    inst._active_slider = nil  -- id of slider currently owning the touch
    inst._active_sv     = nil  -- scrollview currently winning a drag gesture
    inst._sv_candidates = {}   -- scrollviews armed on this press

    -- ── Theme: copy defaults, caller can mutate inst.theme ───
    inst.theme = {}
    for k, v in pairs(DEF_THEME) do
        if type(v) == "table" then   -- copy nested tables (text_styles) per instance
            local c = {}
            for k2, v2 in pairs(v) do c[k2] = v2 end
            v = c
        end
        inst.theme[k] = v
    end

    -- ── Root node pivot offset ────────────────────────────────
    -- Defold positions nodes relative to their pivot. The panel
    -- root may have a non-NW pivot, so we compute an offset so
    -- that all child positions are expressed in NW-origin space.
    local r_sz  = gui.get_size(inst._root)
    local r_piv = gui.get_pivot(inst._root)
    local ox, oy = 0, 0
    if r_piv == gui.PIVOT_E or r_piv == gui.PIVOT_NE or r_piv == gui.PIVOT_SE then
        ox = -r_sz.x
    elseif r_piv == gui.PIVOT_CENTER or r_piv == gui.PIVOT_N or r_piv == gui.PIVOT_S then
        ox = -r_sz.x * 0.5
    end
    if r_piv == gui.PIVOT_S or r_piv == gui.PIVOT_SE or r_piv == gui.PIVOT_SW then
        oy = -r_sz.y
    elseif r_piv == gui.PIVOT_CENTER or r_piv == gui.PIVOT_E or r_piv == gui.PIVOT_W then
        oy = -r_sz.y * 0.5
    end
    inst._pivot_offset = v3(ox, oy, 0)

    -- ── Virtual GUI dimensions ────────────────────────────────
    -- _gui_w/h  = virtual canvas (e.g. 2048×1536) — always fixed
    -- _window_w/h = real OS window pixels — updated on resize
    -- All h_reserved values are in virtual GUI units.
    inst._gui_w   = gui.get_width()
    inst._gui_h   = gui.get_height()
    inst._window_w = inst._gui_w
    inst._window_h = inst._gui_h
    local ok, ww, wh = pcall(function()
        local w, h = window.get_size(); return w, h
    end)
    if ok and ww and ww > 0 then
        inst._window_w = ww
        inst._window_h = wh
    end

    -- ── Header ───────────────────────────────────────────────
    inst._header   = nil
    inst._header_h = 0
    if options.show_header ~= false then
        HDR.build(inst, options)
        inst._header_h = options.header_height or inst.theme.header_h
    end

    -- ── Optional snap position ────────────────────────────────
    inst._options = options
    if options.position then
        inst:set_position(options.position, options.position_margin or 0)
    end

    return inst
end

-- ════════════════════════════════════════════════════════════════
--  INTERNAL HELPERS  (called as inst:method() from sub-modules)
-- ════════════════════════════════════════════════════════════════

-- Auto-incrementing id generator
function M:_next_id(hint)
    self._seq = self._seq + 1
    return "dgui_" .. (hint or "n") .. "_" .. self._seq
end

-- Create a box node, parent it, apply pivot-offset when root-level
function M:_box(id, pos, size, col, parent)
    local n = gui.new_box_node(pos, size)
    gui.set_id(n, id)
    gui.set_color(n, mk(col or self.theme.surface))
    gui.set_pivot(n, gui.PIVOT_NW)
    gui.set_xanchor(n, gui.ANCHOR_NONE)
    gui.set_yanchor(n, gui.ANCHOR_NONE)
    gui.set_parent(n, parent or self._root, false)
    if not parent then
        gui.set_position(n, pos + self._pivot_offset)
    end
    return n
end

-- Create a text node, parent it
function M:_text(id, str, pos, col, font, parent)
    local n = gui.new_text_node(pos, str or "")
    gui.set_id(n, id)
    gui.set_color(n, mk(col or self.theme.text))
    gui.set_font(n, font or self.theme.font)
    gui.set_pivot(n, gui.PIVOT_W)
    gui.set_xanchor(n, gui.ANCHOR_NONE)
    gui.set_yanchor(n, gui.ANCHOR_NONE)
    gui.set_parent(n, parent or self._root, false)
    return n
end

-- If you scale the root panel (gui.set_scale), tell dragon-gui so touch-drag
-- scrolling moves content 1:1 with the finger (textarea + tab strip).
function M:set_content_scale(sc) self._content_scale = sc or 1 end

-- Apply text options + set text through the rich-text pipeline.
-- (call AFTER the node's pivot/parent are final)
function M:_rich(node, str, topts)
    TX.style_node(self, node, topts)
    TX.set(self, node, str, topts)
end

-- Reflow every container above a widget (after its size/visibility changed)
function M:_reflow_chain(id)
    local current_id = id
    for _ = 1, 8 do  -- max depth guard
        local ctype, cid, centry, sec_id = RF.find_parent_container(self, current_id)
        if not ctype then break end
        if ctype == "scrollview" then
            RF.sv_reflow(self, centry); break
        elseif ctype == "vstack" then
            RF.vstack_reflow(self, centry); current_id = cid
        elseif ctype == "hstack" then
            RF.hstack_reflow(self, centry); current_id = cid
        elseif ctype == "accordion" then
            RF.accordion_section_reflow(self, centry, sec_id); break
        else
            break
        end
    end
end

-- Register a widget in the node registry
function M:_store(id, wtype, node, schema, state, size)
    self._nodes[id] = {
        node        = node,
        widget_type = wtype,
        schema      = schema,
        state       = state or {},
        size        = size  or { w = 0, h = 0 },
        visible     = true,
    }
end

-- ── Internal build dispatcher ─────────────────────────────────
function M:_build(schema, parent_node)
    local builder = BUILDERS[schema.type]
    if not builder then
        print("[dgui] unknown widget type: " .. tostring(schema.type))
        return { w = 0, h = 0 }
    end

    local sz = builder(schema, self, parent_node)

    -- Apply initial hidden state if schema.visible == false
    if schema.visible == false and schema.id then
        local entry = self._nodes[schema.id]
        if entry then
            entry.visible = false
            gui.set_enabled(entry.node, false)
            self._needs_reflow = true  -- flag for post-build reflow pass
        end
    end

    return sz
end

-- ════════════════════════════════════════════════════════════════
--  PUBLIC API
-- ════════════════════════════════════════════════════════════════

-- ── add(schema) ───────────────────────────────────────────────
-- Build a widget tree from a schema table and attach it to the
-- root.  Runs a full reflow pass if any widget started hidden.
function M:add(schema)
    schema._abs_x = schema._abs_x or schema.x or 0
    schema._abs_y = schema._abs_y or schema.y or 0
    self:_build(schema, self._root)

    if self._needs_reflow then
        self._needs_reflow = false
        -- Reflow innermost containers first so sizes propagate outward
        for _, entry in pairs(self._nodes) do
            if entry.widget_type == "vstack" then RF.vstack_reflow(self, entry) end
        end
        for _, entry in pairs(self._nodes) do
            if entry.widget_type == "hstack" then RF.hstack_reflow(self, entry) end
        end
        for _, entry in pairs(self._nodes) do
            if entry.widget_type == "accordion" then
                for _, sec_id in ipairs(entry.state.section_order or {}) do
                    if entry.state.sections[sec_id].is_open then
                        RF.accordion_section_reflow(self, entry, sec_id)
                    end
                end
            end
        end
        for _, entry in pairs(self._nodes) do
            if entry.widget_type == "scrollview" then RF.sv_reflow(self, entry) end
        end

    end
end

-- ── destroy() ─────────────────────────────────────────────────
-- Delete all managed GUI nodes.  Call in final().
function M:destroy()
    for _, e in pairs(self._nodes) do
        if e.node then pcall(gui.delete_node, e.node) end
    end
    if self._header then pcall(gui.delete_node, self._header.bar) end
    self._nodes = {}
end

-- ── set_visible(id, bool) ─────────────────────────────────────
-- Show/hide a widget and reflow its parent container chain so
-- siblings shift to fill the gap.
function M:set_visible(id, visible)
    local entry = self._nodes[id]
    if not entry then
        print("[dgui] set_visible(): no widget '" .. tostring(id) .. "'")
        return
    end

    entry.visible = visible
    gui.set_enabled(entry.node, visible)

    self:_reflow_chain(id)
end

-- ── set_position(pos, margin) ─────────────────────────────────
-- Snap the root panel to a position constant (M.POS.*).
function M:set_position(pos, margin)
    local m  = margin or 0
    local bw = self._gui_w
    local bh = self._gui_h
    local rsz = gui.get_size(self._root)
    local pw, ph = rsz.x, rsz.y
    local x, y

    local p = pos or M.POS.TOP_LEFT
    if     p == M.POS.TOP_LEFT    then x = m;              y = bh - m
    elseif p == M.POS.TOP_CENTER  then x = (bw - pw) * .5; y = bh - m
    elseif p == M.POS.TOP_RIGHT   then x = bw - pw - m;    y = bh - m
    elseif p == M.POS.MID_LEFT    then x = m;              y = (bh + ph) * .5
    elseif p == M.POS.CENTER      then x = (bw - pw) * .5; y = (bh + ph) * .5
    elseif p == M.POS.MID_RIGHT   then x = bw - pw - m;    y = (bh + ph) * .5
    elseif p == M.POS.BOT_LEFT    then x = m;              y = ph + m
    elseif p == M.POS.BOT_CENTER  then x = (bw - pw) * .5; y = ph + m
    elseif p == M.POS.BOT_RIGHT   then x = bw - pw - m;    y = ph + m
    else   x = 0; y = bh
    end
    gui.set_position(self._root, vmath.vector3(x, y, 0))
end

-- ── available_h(reserved) / available_w() ────────────────────
-- Convenience: returns canvas space not occupied by header / given
-- reserved pixels.  All values in virtual GUI units.
function M:available_h(reserved)
    return math.max(50, self._gui_h - self._header_h - (reserved or 0))
end

function M:available_w()
    return gui.get_size(self._root).x
end

-- ── refresh_layout() ──────────────────────────────────────────
-- Call from window.set_listener on WINDOW_EVENT_RESIZED.
-- Updates cached dimensions, then re-resolves all scrollview clip
-- heights so they match the new window size.
function M:refresh_layout()
    -- Refresh cached dimensions first — resolvers read _gui_h
    self._gui_w  = gui.get_width()
    self._gui_h  = gui.get_height()
    local ok, ww, wh = pcall(function()
        local w, h = window.get_size(); return w, h
    end)
    if ok and ww and ww > 0 then
        self._window_w = ww
        self._window_h = wh
    end

    for _, entry in pairs(self._nodes) do
        -- Resize scrollviews
        if entry.widget_type == "scrollview" then
            local st = entry.state
            if st.h_resolver then
                local new_h = st.h_resolver()   -- uses actual window size
                if math.abs(new_h - st.clip_h) > 1 then
                    -- Resize clip node
                    local clip_sz = gui.get_size(st.clip_node)
                    gui.set_size(st.clip_node, vmath.vector3(clip_sz.x, new_h, 0))
                    -- Resize scrollbar track
                    if st.sb_bar then
                        local bar_sz = gui.get_size(st.sb_bar)
                        gui.set_size(st.sb_bar, vmath.vector3(bar_sz.x, new_h, 0))
                    end
                    -- Content visual size must be >= clip for stencil to work
                    local cont_sz = gui.get_size(st.content_node)
                    gui.set_size(st.content_node, vmath.vector3(
                        cont_sz.x, math.max(st.content_h, new_h), 0))
                    -- Update scroll state
                    st.clip_h     = new_h
                    st.max_scroll = math.max(0, st.content_h - new_h)
                    st.scroll_y   = math.min(st.scroll_y, st.max_scroll)
                    -- Update grip size
                    if st.sb_grip and st.content_h > 0 then
                        local grip_h = math.max(24,
                            (new_h / math.max(st.content_h, new_h)) * new_h)
                        local grip_sz = gui.get_size(st.sb_grip)
                        gui.set_size(st.sb_grip,
                            vmath.vector3(grip_sz.x, grip_h, 0))
                    end
                    RF.sv_apply_scroll(st)
                end
            end
            -- Resize tabviews
        elseif entry.widget_type == "tabview" then
            local st = entry.state
            if st.h_resolver then
                local new_h = st.h_resolver()
                if math.abs(new_h - entry.size.h) > 1 then
                    TV.resize(entry, new_h)
                end
            end
        end
    end
end

-- ── Header convenience setters ────────────────────────────────
function M:set_header_visible(v) HDR.set_visible(self, v) end
function M:set_header_title(text) HDR.set_title(self, text) end

-- ════════════════════════════════════════════════════════════════
--  VALUE API  (delegates to dgui_value_api)
-- ════════════════════════════════════════════════════════════════

function M:get_value(id)           return VA.get_value(self, id) end
function M:get_values()            return VA.get_values(self) end
function M:set_value(id, value)    VA.set_value(self, id, value) end
function M:on_change(fn)           VA.on_change(self, fn) end

-- ════════════════════════════════════════════════════════════════
--  COLOR API  (delegates to dgui_color_api)
-- ════════════════════════════════════════════════════════════════

function M:set_color(id, color)              CA.set_color(self, id, color) end
function M:reset_color(id)                   CA.reset_color(self, id) end
function M:set_header_enabled(id, enabled)   CA.set_header_enabled(self, id, enabled) end
function M:set_header_buttons_enabled(en)    CA.set_header_buttons_enabled(self, en) end
function M:is_header_button_enabled(id)      CA.is_header_button_enabled(self, id) end

-- ════════════════════════════════════════════════════════════════
--  TABS (dynamic) · TEXTAREA · ICONS
-- ════════════════════════════════════════════════════════════════

function M:_tabview(id)
    local e = self._nodes[id]
    if not e or e.widget_type ~= "tabview" then
        print("[dgui] no tabview '" .. tostring(id) .. "'")
        return nil
    end
    return e
end

-- ui:add_tab("tabs", { id="log", label="Log", icon="ic_log", select=true }, { children... })
-- Returns the tab id.
function M:add_tab(tv_id, def, children)
    local e = self:_tabview(tv_id); if not e then return nil end
    return TV.add_tab(self, e, def, children)
end
function M:remove_tab(tv_id, tab_id)
    local e = self:_tabview(tv_id); if not e then return false end
    return TV.remove_tab(self, e, tab_id)
end
function M:select_tab(tv_id, tab_id)
    local e = self:_tabview(tv_id); if not e then return end
    VA.set_value(self, tv_id, tab_id)
end
function M:set_tab_label(tv_id, tab_id, text)
    local e = self:_tabview(tv_id); if e then TV.set_tab_label(e, tab_id, text) end
end
function M:set_tab_icon(tv_id, tab_id, icon)
    local e = self:_tabview(tv_id); if e then TV.set_tab_icon(e, tab_id, icon) end
end
function M:get_tabs(tv_id)
    local e = self:_tabview(tv_id); if not e then return {} end
    return TV.get_tab_ids(e)
end
-- Append a widget schema to an existing tab panel
function M:add_to_tab(tv_id, tab_id, schema)
    local e = self:_tabview(tv_id); if not e then return nil end
    return TV.add_to_tab(self, e, tab_id, schema)
end

-- Textarea helpers (get/set via get_value / set_value as usual)
function M:append_text(id, text)
    local e = self._nodes[id]
    if e and e.widget_type == "textarea" then TA.append_text(self, id, e, text) end
end
function M:focus_textarea(id) TA.focus(self, id) end
function M:blur_textarea()    TA.blur(self) end

-- ── Textarea cursor / selection / clipboard API ───────
-- ui:textarea_<name>(id, ...) — see dgui_textarea.lua TA.PUBLIC:
--   get_text get_selection has_selection get_cursor get_selection_range
--   set_cursor set_selection clear_selection select_all select_word
--   select_line get_line get_line_count insert delete_selection
--   delete_line copy cut paste recalibrate
for _, name in ipairs(TA.PUBLIC) do
    M["textarea_" .. name] = function(self, id, ...)
        return TA.call(self, id, name, ...)
    end
end

-- Plug in a real clipboard later, e.g.
--   ui:set_clipboard({ set = function(t) clipboard.copy(t) end,
--                      get = function() return clipboard.paste() end })
-- Without a provider an in-memory clipboard is used.
function M:set_clipboard(provider) TA.set_clipboard(provider) end

-- Change a button's icon (nil removes it)
function M:set_icon(id, icon)
    local e = self._nodes[id]
    if e and e.widget_type == "button" and e.state.content then
        IC.set_icon(e.state.content, icon)
    else
        print("[dgui] set_icon(): '" .. tostring(id) .. "' is not a button")
    end
end

-- ════════════════════════════════════════════════════════════════
--  RICH TEXT
-- ════════════════════════════════════════════════════════════════
-- Force rich-text support on/off (nil = auto-detect gui.get_layout_objects)
function M.set_rich_support(v) TX.set_support(v) end

-- Interactive <link> objects arrive as messages to the GUI script.
-- Forward them from your gui script:
--     function on_message(self, message_id, message, sender)
--         if self.ui:on_message(message_id, message, sender) then return end
--     end
-- and listen with  ui:on_link(function(event, link_id, src, msg) end)
-- where event = "clicked" | "hovered" | "unhovered".
local LINK_EVENTS = {
    [hash("text_object_clicked")]   = "clicked",
    [hash("text_object_hovered")]   = "hovered",
    [hash("text_object_unhovered")] = "unhovered",
}
function M:on_link(fn) self._link_handler = fn end
function M:on_message(message_id, message, sender)
    local ev = LINK_EVENTS[message_id]
    if not ev then return false end
    if self._link_handler then
        self._link_handler(ev, message and message.id, message and message.src, message)
    end
    return true
end

-- Legacy shims
function M:get(id)       return VA.get(self, id) end
function M:set(id, props) VA.set(self, id, props) end

-- ════════════════════════════════════════════════════════════════
--  INPUT  (delegates to dgui_input)
-- ════════════════════════════════════════════════════════════════

function M:on_input(action_id, action)
    return INP.on_input(self, action_id, action)
end

-- ════════════════════════════════════════════════════════════════
--  DEBUG
-- ════════════════════════════════════════════════════════════════

function M:debug_scrollviews()
    local ok, ww, wh = pcall(function()
        local w, h = window.get_size(); return w, h
    end)
    if not ok then ww, wh = -1, -1 end

    local root_sz = gui.get_size(self._root)
    print("══════════════════════════════════════════")
    print("[DGUI DEBUG] ── Scrollview Diagnostics ──")
    print(("  window.get_size()   : %d x %d"):format(ww, wh))
    print(("  gui.get_width/h()   : %d x %d"):format(self._gui_w, self._gui_h))
    print(("  root node size      : %.0f x %.0f"):format(root_sz.x, root_sz.y))
    print(("  _header_h stored    : %d"):format(self._header_h or -1))
    print(("  _window_w/h cached  : %d x %d"):format(
        self._window_w or -1, self._window_h or -1))
    print("──────────────────────────────────────────")

    local found = 0
    for id, entry in pairs(self._nodes) do
        if entry.widget_type == "scrollview" then
            found = found + 1
            local st       = entry.state
            local clip_sz  = gui.get_size(st.clip_node)
            local cont_sz  = gui.get_size(st.content_node)
            local clip_pos = gui.get_position(st.clip_node)
            local cont_pos = gui.get_position(st.content_node)

            print(("[sv] id = '%s'"):format(id))
            print(("     schema.h          = %s"):format(tostring(entry.schema.h)))
            print(("     schema.h_reserved = %s"):format(tostring(entry.schema.h_reserved)))
            print(("     has h_resolver    = %s"):format(st.h_resolver and "YES" or "NO"))
            if st.h_resolver then
                print(("     h_resolver()      = %.0f"):format(st.h_resolver()))
            end
            print(("     state.clip_h      = %.0f (stored)"):format(st.clip_h or -1))
            print(("     state.content_h   = %.0f"):format(st.content_h or -1))
            print(("     state.max_scroll  = %.0f"):format(st.max_scroll or -1))
            print(("     state.scroll_y    = %.0f"):format(st.scroll_y or -1))
            print(("     clip node size    : %.0f x %.0f"):format(clip_sz.x, clip_sz.y))
            print(("     clip node pos     : %.0f, %.0f"):format(clip_pos.x, clip_pos.y))
            print(("     content node size : %.0f x %.0f"):format(cont_sz.x, cont_sz.y))
            print(("     content node pos  : %.0f, %.0f"):format(cont_pos.x, cont_pos.y))

            if (st.max_scroll or 0) <= 0 then
                print("     ⚠ max_scroll=0 — content fits clip, NO SCROLL NEEDED")
                print(("       content_h(%.0f) <= clip_h(%.0f)"):format(
                    st.content_h or 0, st.clip_h or 0))
            else
                print(("     ✓ scroll range OK: 0 → %.0f px"):format(st.max_scroll))
            end
            if clip_sz.y ~= (st.clip_h or 0) then
                print(("     ⚠ MISMATCH: clip visual(%.0f) ≠ state.clip_h(%.0f)"):format(
                    clip_sz.y, st.clip_h or 0))
            end
            print("──────────────────────────────────────────")
        end
    end

    if found == 0 then print("  ⚠ No scrollview widgets found in _nodes!") end
    print("══════════════════════════════════════════")
end

return M