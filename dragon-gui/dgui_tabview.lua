-- ============================================================
--  dragon-gui/dgui_tabview.lua
--
--  LAZY PANELS (opt-in):  lazy_panels = true  in the tabview schema
--  Only the SELECTED tab's widgets exist as GUI nodes.  Every other tab
--  is just its tab-strip button + Lua data.  Switching tabs destroys the
--  old panel and builds the new one, so node usage stays constant no
--  matter how many tabs exist.
--    * `children` of add_tab / panels[...] may be a FUNCTION returning the
--      schema list; it is called every time the panel is (re)built, so it
--      should read the current data from your own tables.
--    * Widget state (text, sliders …) is NOT kept for hidden tabs: mirror it
--      into your data from on_change, and build the panel from that data.
--  Tabview: scrollable tab strip + panels.
--
--  Tabview builder
--  • tab_position = "top" (default) | "left" | "right"
--      left/right = VERTICAL tab strip.  Then:
--        tab_width   = strip width (default theme.vtab_w)
--        tab_height  = height of each tab (default theme.tab_h)
--        tab_align   = "left" (default) | "center"   label alignment
--      top: tab_height = strip height (as before)
--  • Dynamic tabs at runtime:
--        TV.add_tab / TV.remove_tab / TV.set_tab_label / TV.set_tab_icon
--        TV.add_to_tab (append a widget to an existing tab panel)
--    (exposed on the instance as ui:add_tab(), ui:remove_tab() …)
--  • Icons on tabs: tab.icon (flipbook), tab.icon_pos left|right|top,
--    tab.icon_tint = false to keep icon colours untinted.
-- ============================================================

local H   = require("dragon-gui.dgui_helpers")
local A   = require("dragon-gui.dgui_anim")
local IC  = require("dragon-gui.dgui_icon")
local TX  = require("dragon-gui.dgui_text")
local TA  = require("dragon-gui.dgui_textarea")
local v3  = H.v3
local v4  = H.v4
local mk  = H.mk_color
local fb  = H.try_flipbook
local vis = H.is_node_visible

local TV = {}

local TAB_DRAG_THRESHOLD = 6   -- virtual px before the strip scrolls

-- ── Strip scroll offset ───────────────────────────────────────
-- scroll increases → content moves left (horizontal) / up (vertical)
local function apply_strip_scroll(st)
    if st.vertical then
        gui.set_position(st.strip_content, v3(0, st.strip_scroll, 0))
    else
        gui.set_position(st.strip_content, v3(-st.strip_scroll, 0, 0))
    end
end
TV.apply_strip_scroll = apply_strip_scroll

-- ── Geometry ──────────────────────────────────────────────────
-- Panel rectangle (x, y, w, h) in outer-container space.
local function panel_geom(st, w, h)
    local sc = st.strip_cross
    if st.vertical then
        if st.strip_pos == "right" then return 0, 0, w - sc - 2, h end
        return sc + 2, 0, w - sc - 2, h
    end
    return 0, -(sc + 2), w, h - sc - 2
end

-- Length of one tab along the strip's main axis
local function tab_len(st, def, i, n)
    local s, t = st.schema, st.theme
    if def.width and not st.vertical then return def.width end
    if def.height and st.vertical then return def.height end
    if s.tab_flex then
        local base = math.floor(st.strip_main / math.max(n, 1))
        if i == n then return st.strip_main - base * (n - 1) end
        return base
    end
    if st.vertical then return st.tab_main_h end
    if def.label and def.label ~= "" then
        local pad  = s.tab_padding or 14
        local to   = TX.copy_opts(TX.copy_opts({}, s, "tab_"), def)
        local base = math.floor(TX.visible_len(st.inst, def.label, to) * 10
            * TX.scale(st.inst, to)) + pad * 2
        if def.icon and def.icon_pos ~= "top" then
            base = base + (def.icon_size or t.tab_icon_size or 28) + 6
        end
        return math.max(s.tab_min_w or 80, math.min(s.tab_max_w or 140, base))
    end
    return s.tab_min_w or 80
end

-- ── Re-run strip layout (after add / remove / resize / relabel) ─
local function relayout_strip(entry)
    local st, t = entry.state, entry.state.theme
    local n        = #st.tabs
    local cursor   = 0
    local ind_h    = t.tab_indicator_h or 3

    for i, def in ipairs(st.tabs) do
        local tn  = st.tab_nodes[def.id]
        local len = tab_len(st, def, i, n)
        tn.start, tn.len = cursor, len

        local cw, ch
        if st.vertical then cw, ch = st.strip_cross, len
        else                cw, ch = len, st.strip_cross end

        gui.set_size(tn.bg, v3(cw, ch, 0))
        if st.vertical then
            gui.set_position(tn.bg, v3(cw * 0.5, -(cursor + len * 0.5), 0.5))
        else
            gui.set_position(tn.bg, v3(cursor + len * 0.5, -(ch * 0.5), 0.5))
        end

        -- separator + active indicator
        if st.vertical then
            gui.set_pivot(tn.sep, gui.PIVOT_S)
            gui.set_size(tn.sep, v3(cw, 1, 0))
            gui.set_position(tn.sep, v3(0, -ch * 0.5, 0.1))
            local ix = (st.strip_pos == "right") and -(cw * 0.5 - ind_h * 0.5)
            or  (cw * 0.5 - ind_h * 0.5)
            gui.set_size(tn.indicator, v3(ind_h, ch, 0))
            gui.set_position(tn.indicator, v3(ix, 0, 0.3))
        else
            gui.set_pivot(tn.sep, gui.PIVOT_E)
            gui.set_size(tn.sep, v3(1, ch, 0))
            gui.set_position(tn.sep, v3(cw * 0.5, 0, 0.1))
            gui.set_size(tn.indicator, v3(cw, ind_h, 0))
            gui.set_position(tn.indicator, v3(0, -(ch * 0.5 - ind_h * 0.5), 0.3))
        end
        gui.set_enabled(tn.sep, i < n)

        tn.content.o.w, tn.content.o.h = cw, ch
        IC.layout(tn.content)
        cursor = cursor + len
    end

    st.strip_total    = cursor
    st.strip_overflow = math.max(0, cursor - st.strip_main)
    st.strip_scroll   = math.min(st.strip_scroll, st.strip_overflow)

    local cross = st.strip_cross
    local long  = math.max(cursor, st.strip_main)
    gui.set_size(st.strip_content,
        st.vertical and v3(cross, long, 0) or v3(long, cross, 0))
    apply_strip_scroll(st)
end
TV.relayout = relayout_strip

-- Scroll the strip so a tab is fully visible
function TV.reveal_tab(entry, tab_id)
    local st = entry.state
    local tn = st.tab_nodes[tab_id]
    if not tn or st.strip_overflow <= 0 then return end
    if tn.start < st.strip_scroll then
        st.strip_scroll = tn.start
    elseif tn.start + tn.len > st.strip_scroll + st.strip_main then
        st.strip_scroll = tn.start + tn.len - st.strip_main
    end
    st.strip_scroll = math.max(0, math.min(st.strip_overflow, st.strip_scroll))
    apply_strip_scroll(st)
end

-- ── Registry diff helper (to know which widgets a panel owns) ──
local function snapshot(inst)
    local set = {}
    for k in pairs(inst._nodes) do set[k] = true end
    return set
end

-- ── Append a widget to a tab panel ───────────────────────────
local function add_child(inst, entry, tab_id, child)
    local st    = entry.state
    local panel = st.panel_nodes[tab_id]
    if not panel then
        -- lazy tab that is not built yet: queue the schema for when it is
        local src = st.panel_src[tab_id]
        if st.lazy and type(src) == "table" then src[#src + 1] = child end
        return nil
    end
    local cc = st.panel_cursor[tab_id]
    child._abs_x = st.panel_pad + (child.x or 0)
    child._abs_y = (child.y or 0) + cc

    local before = snapshot(inst)
    local sz = inst:_build(child, panel)
    local ids = st.panel_ids[tab_id]
    for k in pairs(inst._nodes) do
        if not before[k] then ids[#ids + 1] = k end
    end
    st.panel_cursor[tab_id] = cc + sz.h + st.panel_gap
    return sz
end

-- ── Build one tab's strip nodes ───────────────────────────────
local function build_tab_nodes(inst, entry, def, is_act)
    local st, s, t = entry.state, entry.schema, inst.theme
    local pre = st.id .. "_tab_" .. def.id

    local bg = gui.new_box_node(v3(0, 0, 0.5), v3(10, 10, 0))
    gui.set_id(bg, st.id .. "_tab_bg_" .. def.id)
    gui.set_color(bg, mk(is_act and t.tab_bg_active or t.tab_bg))
    gui.set_pivot(bg, gui.PIVOT_CENTER)
    gui.set_xanchor(bg, gui.ANCHOR_NONE)
    gui.set_yanchor(bg, gui.ANCHOR_NONE)
    gui.set_parent(bg, st.strip_content, false)
    fb(bg, is_act and (def.active_texture or s.tab_active_texture)
        or (def.idle_texture   or s.tab_idle_texture))

    local sep = gui.new_box_node(v3(0, 0, 0.1), v3(1, 1, 0))
    gui.set_id(sep, pre .. "_sep")
    gui.set_color(sep, mk(t.border))
    gui.set_pivot(sep, gui.PIVOT_E)
    gui.set_xanchor(sep, gui.ANCHOR_NONE)
    gui.set_yanchor(sep, gui.ANCHOR_NONE)
    gui.set_parent(sep, bg, false)

    local indicator = gui.new_box_node(v3(0, 0, 0.3), v3(10, 3, 0))
    gui.set_id(indicator, pre .. "_ind")
    gui.set_color(indicator, mk(is_act and t.tab_indicator or v4(0, 0, 0, 0)))
    gui.set_pivot(indicator, gui.PIVOT_CENTER)
    gui.set_xanchor(indicator, gui.ANCHOR_NONE)
    gui.set_yanchor(indicator, gui.ANCHOR_NONE)
    gui.set_parent(indicator, bg, false)

    local txt_col = is_act and t.tab_text_active or t.tab_text
    local tint    = (def.icon_tint ~= false) and (s.tab_icon_tint ~= false)
    -- Text options: tabview-level tab_rich / tab_text_style / tab_text_scale …,
    -- overridden per tab by rich / text_style / text_scale …
    local content = IC.build(inst, bg, TX.copy_opts(TX.copy_opts({
        id_prefix  = pre,
        w = 10, h = 10,
        text       = def.label or "",
        text_color = txt_col,
        icon       = def.icon,
        icon_pos   = def.icon_pos or s.tab_icon_pos,
        icon_size  = def.icon_size or t.tab_icon_size,
        icon_color = tint and txt_col or nil,
        align      = st.vertical and (s.tab_align or "left") or s.tab_align,
        pad        = s.tab_padding or 14,
    }, s, "tab_"), def))

    st.tab_nodes[def.id] = {
        bg = bg, sep = sep, indicator = indicator,
        content = content, lbl = content.lbl, icon = content.icon,
        tint = tint,
        idle_texture   = def.idle_texture   or s.tab_idle_texture,
        active_texture = def.active_texture or s.tab_active_texture,
        start = 0, len = 0,
    }
end

-- ── Build one tab's panel (+ its initial children) ────────────
local function resolve_children(src)
    if type(src) == "function" then return src() or {} end
    return src or {}
end

local function make_panel(inst, entry, def, enabled)
    local st, s, t = entry.state, entry.schema, inst.theme
    local px, py, pw, ph = panel_geom(st, st.w, st.h)

    local panel = gui.new_box_node(v3(px, py, 0.1), v3(pw, ph, 0))
    gui.set_id(panel, st.id .. "_panel_" .. def.id)
    gui.set_color(panel, mk(s.panel_background_color or t.surface))
    fb(panel, s.panel_background_texture)
    gui.set_pivot(panel, gui.PIVOT_NW)
    gui.set_xanchor(panel, gui.ANCHOR_NONE)
    gui.set_yanchor(panel, gui.ANCHOR_NONE)
    gui.set_parent(panel, st.outer, false)
    gui.set_enabled(panel, enabled)

    st.panel_nodes[def.id]  = panel
    st.panel_cursor[def.id] = st.panel_pad
    st.panel_ids[def.id]    = {}

    for _, child in ipairs(resolve_children(st.panel_src[def.id])) do
        add_child(inst, entry, def.id, child)
    end
end

local function build_panel(inst, entry, def, children, enabled)
    local st = entry.state
    st.panel_src[def.id] = children
    -- lazy: a hidden tab gets no panel node and no widgets at all
    if st.lazy and not enabled then return end
    make_panel(inst, entry, def, enabled)
end

local function tab_def(st, tab_id)
    for _, d in ipairs(st.tabs) do if d.id == tab_id then return d end end
end

-- Delete a tab's panel node (its whole subtree goes with it) and forget the
-- widgets that lived in it.  Safe to call when the panel is not built.
local function destroy_panel(inst, entry, tab_id)
    local st    = entry.state
    local panel = st.panel_nodes[tab_id]
    if not panel then return end

    -- blur first (while its nodes still exist) if the focused textarea is ours
    local ids = st.panel_ids[tab_id] or {}
    if inst._focus_ta then
        for _, wid in ipairs(ids) do
            if wid == inst._focus_ta then TA.blur(inst); break end
        end
    end

    for _, wid in ipairs(ids) do
        inst._nodes[wid] = nil
        if inst._active_slider == wid then inst._active_slider = nil end
        if inst._active_ta == wid then inst._active_ta = nil end
        if inst._focus_ta == wid then inst._focus_ta = nil end
    end
    inst._active_sv, inst._sv_candidates = nil, {}

    pcall(gui.delete_node, panel)
    st.panel_nodes[tab_id]  = nil
    st.panel_ids[tab_id]    = {}
    st.panel_cursor[tab_id] = st.panel_pad
end

-- ── Switch active tab ─────────────────────────────────────────
local function select_tab(entry, new_id, theme, silent)
    local st = entry.state
    if st.active_tab == new_id then return end
    if not st.tab_nodes[new_id] then
        print("[dgui] select_tab(): no tab '" .. tostring(new_id) .. "'")
        return
    end
    local old_id = st.active_tab

    local old_tn = old_id and st.tab_nodes[old_id]
    if old_tn then
        gui.animate(old_tn.bg, "color", mk(theme.tab_bg), gui.EASING_OUTQUAD, 0.12, 0)
        if old_tn.idle_texture then fb(old_tn.bg, old_tn.idle_texture) end
        gui.animate(old_tn.indicator, "color", v4(0, 0, 0, 0), gui.EASING_OUTQUAD, 0.10, 0)
        gui.animate(old_tn.lbl, "color", mk(theme.tab_text), gui.EASING_OUTQUAD, 0.12, 0)
        if old_tn.icon and old_tn.tint then
            gui.animate(old_tn.icon, "color", mk(theme.tab_text), gui.EASING_OUTQUAD, 0.12, 0)
        end
    end
    if old_id and st.panel_nodes[old_id] then
        if st.lazy and st.inst then
            destroy_panel(st.inst, entry, old_id)
        else
            gui.set_enabled(st.panel_nodes[old_id], false)
        end
    end

    local new_tn = st.tab_nodes[new_id]
    gui.animate(new_tn.bg, "color", mk(theme.tab_bg_active), gui.EASING_OUTQUAD, 0.12, 0)
    if new_tn.active_texture then fb(new_tn.bg, new_tn.active_texture) end
    gui.animate(new_tn.indicator, "color", mk(theme.tab_indicator), gui.EASING_OUTQUAD, 0.10, 0)
    gui.animate(new_tn.lbl, "color", mk(theme.tab_text_active), gui.EASING_OUTQUAD, 0.12, 0)
    if new_tn.icon and new_tn.tint then
        gui.animate(new_tn.icon, "color", mk(theme.tab_text_active), gui.EASING_OUTQUAD, 0.12, 0)
    end
    A.tap(new_tn.bg, theme)
    if st.lazy and st.inst and not st.panel_nodes[new_id] then
        local d = tab_def(st, new_id)
        if d then make_panel(st.inst, entry, d, true) end
    end
    if st.panel_nodes[new_id] then gui.set_enabled(st.panel_nodes[new_id], true) end

    -- Textareas measured while their panel was hidden may have stale metrics
    local inst = st.inst
    if inst then
        for _, wid in ipairs(st.panel_ids[new_id] or {}) do
            local e = inst._nodes[wid]
            if e and e.widget_type == "textarea" then TA.refresh_entry(inst, e) end
        end
    end

    st.active_tab = new_id
    TV.reveal_tab(entry, new_id)
    if not silent and entry.schema.on_tab_change then
        entry.schema.on_tab_change(new_id)
    end
end
TV.select_tab = select_tab

-- ════════════════════════════════════════════════════════════════
--  BUILD
-- ════════════════════════════════════════════════════════════════
function TV.build(inst, s, parent_node)
    local id     = s.id or inst:_next_id("tv")
    local w      = s.w or 320
    local t      = inst.theme
    local tabs   = s.tabs or {}
    local panels = s.panels or {}

    local pos      = s.tab_position or (s.vertical and "left") or "top"
    local vertical = (pos == "left" or pos == "right")
    local strip_pos = vertical and pos or "top"
    local strip_cross, tab_main_h
    if vertical then
        strip_cross = s.tab_width or t.vtab_w
        tab_main_h  = s.tab_height or t.tab_h
    else
        strip_cross = s.tab_height or t.tab_h
        tab_main_h  = strip_cross
    end

    -- Window-aware height (see dgui_helpers.window_virtual_height)
    local min_h = vertical and 120 or (strip_cross + 100)
    local function resolve_tv_h()
        if type(s.h) == "function" then
            return math.max(min_h, s.h())
        elseif s.h_reserved ~= nil then
            return math.max(min_h,
                H.window_virtual_height(inst) - inst._header_h - s.h_reserved)
        elseif type(s.h) == "number" then
            return math.max(min_h, math.min(s.h,
                H.window_virtual_height(inst) - inst._header_h - 20))
        end
        return math.max(min_h,
            H.window_virtual_height(inst) - inst._header_h - 100)
    end
    local h = resolve_tv_h()
    local x = s._abs_x or s.x or 0
    local y = s._abs_y or s.y or 0

    local outer = inst:_box(id .. "_outer", v3(x, -y, 0), v3(w, h, 0), v4(0, 0, 0, 0), parent_node)

    -- Strip geometry
    local sx          = (strip_pos == "right") and (w - strip_cross) or 0
    -- strip_reserved_bottom (vertical only): the tab strip stops this many
    -- units above the bottom, while the panels keep the full height.
    -- Lets you park buttons under the strip without wasting panel space.
    local reserve     = vertical and math.max(0, s.strip_reserved_bottom or 0) or 0
    local strip_w     = vertical and strip_cross or w
    local strip_h     = vertical and (h - reserve) or strip_cross
    local strip_main  = vertical and (h - reserve) or w

    local strip_bg = gui.new_box_node(v3(sx, 0, 0.1), v3(strip_w, strip_h, 0))
    gui.set_id(strip_bg, id .. "_strip_bg")
    gui.set_color(strip_bg, mk(s.tab_strip_color or t.tab_bg))
    fb(strip_bg, s.tab_strip_texture)
    gui.set_pivot(strip_bg, gui.PIVOT_NW)
    gui.set_xanchor(strip_bg, gui.ANCHOR_NONE)
    gui.set_yanchor(strip_bg, gui.ANCHOR_NONE)
    gui.set_parent(strip_bg, outer, false)

    local strip_clip = gui.new_box_node(v3(sx, 0, 0.2), v3(strip_w, strip_h, 0))
    gui.set_id(strip_clip, id .. "_strip_clip")
    gui.set_color(strip_clip, v4(0, 0, 0, 0))
    gui.set_pivot(strip_clip, gui.PIVOT_NW)
    gui.set_xanchor(strip_clip, gui.ANCHOR_NONE)
    gui.set_yanchor(strip_clip, gui.ANCHOR_NONE)
    gui.set_parent(strip_clip, outer, false)
    gui.set_clipping_mode(strip_clip, gui.CLIPPING_MODE_STENCIL)
    gui.set_clipping_visible(strip_clip, false)
    gui.set_clipping_inverted(strip_clip, false)

    local strip_content = gui.new_box_node(v3(0, 0, 0), v3(strip_w, strip_h, 0))
    gui.set_id(strip_content, id .. "_strip_content")
    gui.set_color(strip_content, v4(0, 0, 0, 0))
    gui.set_pivot(strip_content, gui.PIVOT_NW)
    gui.set_xanchor(strip_content, gui.ANCHOR_NONE)
    gui.set_yanchor(strip_content, gui.ANCHOR_NONE)
    gui.set_parent(strip_content, strip_clip, false)

    -- Border between strip and panel
    local bx, by, bw, bh
    if not vertical then
        bx, by, bw, bh = 0, -strip_cross, w, 2
    elseif strip_pos == "right" then
        bx, by, bw, bh = w - strip_cross - 2, 0, 2, h - reserve
    else
        bx, by, bw, bh = strip_cross, 0, 2, h - reserve
    end
    local strip_border = gui.new_box_node(v3(bx, by, 0.15), v3(bw, bh, 0))
    gui.set_id(strip_border, id .. "_strip_border")
    gui.set_color(strip_border, mk(t.border))
    gui.set_pivot(strip_border, gui.PIVOT_NW)
    gui.set_xanchor(strip_border, gui.ANCHOR_NONE)
    gui.set_yanchor(strip_border, gui.ANCHOR_NONE)
    gui.set_parent(strip_border, outer, false)

    -- State (registered BEFORE panel children are built so nested
    -- widgets can be diffed against the registry)
    local st = {
        id = id, schema = s, theme = t, outer = outer, inst = inst,
        w = w, h = h,
        vertical = vertical, strip_pos = strip_pos,
        strip_cross = strip_cross, tab_main_h = tab_main_h,
        strip_main = strip_main, strip_reserve = reserve,
        strip_bg = strip_bg, strip_clip = strip_clip,
        strip_content = strip_content, strip_border = strip_border,
        strip_scroll = 0, strip_overflow = 0, strip_total = 0,
        gesture = nil,
        h_resolver = resolve_tv_h,
        active_tab = nil,
        tabs = {}, tab_nodes = {}, panel_nodes = {},
        panel_cursor = {}, panel_ids = {}, panel_src = {},
        lazy = (s.lazy_panels == true),
        panel_pad = s.panel_padding or 12,
        panel_gap = s.panel_gap or 12,
    }
    inst:_store(id, "tabview", outer, s, st, { w = w, h = h })
    local entry = inst._nodes[id]

    -- Initial tabs
    for i, tab in ipairs(tabs) do
        tab.id = tab.id or ("tab_" .. i)
        st.tabs[i] = tab
        build_tab_nodes(inst, entry, tab, i == 1)
    end
    st.active_tab = tabs[1] and tabs[1].id or nil
    relayout_strip(entry)
    for i, tab in ipairs(tabs) do
        build_panel(inst, entry, tab, panels[tab.id] or tab.children, i == 1)
    end

    return { w = w, h = h }
end

-- ════════════════════════════════════════════════════════════════
--  DYNAMIC TABS
-- ════════════════════════════════════════════════════════════════

-- def = { id?, label?, icon?, icon_pos?, width?|height?, index?, select?,
--         children? }.  Returns the tab id (or nil on failure).
function TV.add_tab(inst, entry, def, children)
    local st = entry.state
    def.id = def.id or inst:_next_id("tab")
    if st.tab_nodes[def.id] then
        print("[dgui] add_tab(): duplicate tab id '" .. def.id .. "'")
        return nil
    end
    local index = math.max(1, math.min(#st.tabs + 1, def.index or (#st.tabs + 1)))
    table.insert(st.tabs, index, def)

    local first = (st.active_tab == nil)
    build_tab_nodes(inst, entry, def, false)
    build_panel(inst, entry, def, children or def.children, false)
    relayout_strip(entry)

    if first then
        select_tab(entry, def.id, inst.theme, true)
    elseif def.select then
        select_tab(entry, def.id, inst.theme)
    end
    return def.id
end

function TV.remove_tab(inst, entry, tab_id)
    local st = entry.state
    local tn = st.tab_nodes[tab_id]
    if not tn then
        print("[dgui] remove_tab(): no tab '" .. tostring(tab_id) .. "'")
        return false
    end
    local index
    for i, d in ipairs(st.tabs) do if d.id == tab_id then index = i; break end end
    local was_active = (st.active_tab == tab_id)

    -- Drop the panel (node subtree + registry entries) if it is built
    destroy_panel(inst, entry, tab_id)
    pcall(gui.delete_node, tn.bg)   -- children (sep, indicator, content) go with it

    st.tab_nodes[tab_id], st.panel_nodes[tab_id] = nil, nil
    st.panel_cursor[tab_id], st.panel_ids[tab_id] = nil, nil
    st.panel_src[tab_id] = nil
    table.remove(st.tabs, index)
    relayout_strip(entry)

    if was_active then
        st.active_tab = nil
        local nb = st.tabs[math.min(index, #st.tabs)]
        if nb then select_tab(entry, nb.id, inst.theme) end
    end
    return true
end

function TV.set_tab_label(entry, tab_id, text)
    local tn = entry.state.tab_nodes[tab_id]
    if not tn then return end
    for _, d in ipairs(entry.state.tabs) do if d.id == tab_id then d.label = text end end
    IC.set_text(tn.content, text)
    relayout_strip(entry)
end

-- anim = nil removes the icon
function TV.set_tab_icon(entry, tab_id, anim)
    local st = entry.state
    local tn = st.tab_nodes[tab_id]
    if not tn then return end
    for _, d in ipairs(st.tabs) do if d.id == tab_id then d.icon = anim end end
    IC.set_icon(tn.content, anim)
    tn.icon = tn.content.icon
    if tn.icon and tn.tint then
        local t = st.theme
        gui.set_color(tn.icon, mk(tab_id == st.active_tab and t.tab_text_active or t.tab_text))
    end
    relayout_strip(entry)
end

function TV.get_tab_ids(entry)
    local out = {}
    for i, d in ipairs(entry.state.tabs) do out[i] = d.id end
    return out
end

-- Append a widget schema to an existing tab panel
function TV.add_to_tab(inst, entry, tab_id, schema)
    return add_child(inst, entry, tab_id, schema)
end

-- ════════════════════════════════════════════════════════════════
--  RESIZE  (window resized → new height from h_resolver)
-- ════════════════════════════════════════════════════════════════
function TV.resize(entry, new_h)
    local st = entry.state
    st.h = new_h
    gui.set_size(entry.node, v3(st.w, new_h, 0))
    local _, _, pw, ph = panel_geom(st, st.w, new_h)
    for _, panel in pairs(st.panel_nodes) do gui.set_size(panel, v3(pw, ph, 0)) end
    if st.vertical then
        local sh = new_h - (st.strip_reserve or 0)
        st.strip_main = sh
        gui.set_size(st.strip_bg,     v3(st.strip_cross, sh, 0))
        gui.set_size(st.strip_clip,   v3(st.strip_cross, sh, 0))
        gui.set_size(st.strip_border, v3(2, sh, 0))
        relayout_strip(entry)
    end
    entry.size.h = new_h
end

-- ════════════════════════════════════════════════════════════════
--  INPUT  (strip tap + drag-scroll).  Returns true if consumed.
--  Called per tabview from dgui_input.
-- ════════════════════════════════════════════════════════════════
function TV.handle_input(inst, id, entry, ax, ay, gax, gay, action)
    local st   = entry.state
    local main = st.vertical and gay or gax

    if action.pressed then
        if vis(st.strip_clip) and gui.pick_node(st.strip_clip, ax, ay) then
            local g = { start = main, start_scroll = st.strip_scroll,
                dragging = false, tab = nil }
            for _, def in ipairs(st.tabs) do
                local tn = st.tab_nodes[def.id]
                if tn and gui.pick_node(tn.bg, ax, ay) then g.tab = def.id; break end
            end
            st.gesture = g
            return true
        end
        return false
    end

    local g = st.gesture
    if not g then return false end

    if action.released then
        if not g.dragging and g.tab and st.tab_nodes[g.tab] then
            local old = st.active_tab
            select_tab(entry, g.tab, inst.theme)
            if st.active_tab ~= old and inst._global_on_change then
                inst._global_on_change(id, "tabview", st.active_tab)
            end
        end
        st.gesture = nil
        return true
    end

    if math.abs(main - g.start) > TAB_DRAG_THRESHOLD and st.strip_overflow > 0 then
        g.dragging = true
        -- horizontal: finger left → scroll up ; vertical (y is up): finger up → scroll up
        local d = (st.vertical and (main - g.start) or (g.start - main))
        / (inst._content_scale or 1)
        st.strip_scroll = math.max(0, math.min(st.strip_overflow, g.start_scroll + d))
        apply_strip_scroll(st)
    end
    return true
end

return TV