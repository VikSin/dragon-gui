-- ============================================================
--  dragon-gui/dgui_widgets.lua
--  Leaf widgets: label, button, slider, checkbox, radio,
--  buttongroup.  Each builder returns { w, h }.
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local v3 = H.v3
local v4 = H.v4
local mk = H.mk_color
local fb = H.try_flipbook
local IC = require("dragon-gui.dgui_icon")
local TX = require("dragon-gui.dgui_text")

local W = {}

-- ── Label ─────────────────────────────────────────────────────
-- Text options: rich, text_style, text_scale, leading, tracking,
--               text_outline, text_shadow  (see dgui_text.lua)
-- wrap = true  → word-wrap inside w; height is measured (unless h given)
function W.label(inst, s, parent_node)
    local id = s.id or inst:_next_id("lbl")
    local x  = s._abs_x or s.x or 0
    local y  = s._abs_y or s.y or 0
    local n  = inst:_text(id, "", v3(x, -y, 0), s.color, s.font, parent_node)
    gui.set_pivot(n, gui.PIVOT_NW)

    local o  = TX.copy_opts({}, s)
    local sc = TX.scale(inst, o)
    local w  = s.w or 200
    local h  = s.h or math.floor(28 * sc + 0.5)
    local text = tostring(s.text or "")

    if s.wrap then
        gui.set_line_break(n, true)
        gui.set_size(n, v3(w / sc, 28, 0))
    end
    inst:_rich(n, text, o)
    if s.wrap and not s.h then
        local _, th = H.text_size(n, TX.visible(inst, text, o))
        h = math.max(h, math.floor(th * sc + 0.5))
    end

    inst:_store(id, "label", n, s,
        { text = text, topts = o, auto_h = (s.wrap and not s.h) or false, scale = sc },
        { w = w, h = h })
    return { w = w, h = h }
end

-- ── Button ────────────────────────────────────────────────────
function W.button(inst, s, parent_node)
    local id     = s.id or inst:_next_id("btn")
    local w      = s.w or 160
    local h      = s.h or inst.theme.btn_h
    local x      = s._abs_x or s.x or 0
    local y      = s._abs_y or s.y or 0
    local bg_col = s.disabled and inst.theme.border or (s.color or inst.theme.primary)

    local bg = inst:_box(id .. "_bg", v3(x, -y, 0), v3(w, h, 0), bg_col, parent_node)
    fb(bg, s.idle_texture)
    gui.set_pivot(bg, gui.PIVOT_CENTER)
    gui.set_position(bg, v3(x + w * 0.5, -(y + h * 0.5), 0))

    -- Icon + text content (icon = flipbook name; icon_pos left|right|top)
    local content = IC.build(inst, bg, TX.copy_opts({
        id_prefix  = id,                       -- text node id = id.."_lbl"
        w = w, h = h,
        text       = s.text or "Button",
        text_color = s.text_color or inst.theme.primary_fg,
        font       = s.font,
        icon       = s.icon,
        icon_pos   = s.icon_pos,
        icon_size  = s.icon_size,
        icon_color = s.icon_color,
    }, s))

    inst:_store(id, "button", bg, s, {
        pressed          = false,
        content          = content,
        disabled         = s.disabled or false,
        orig_color       = mk(bg_col),
        idle_texture     = s.idle_texture,
        pressed_texture  = s.pressed_texture,
    }, { w = w, h = h })
    return { w = w, h = h }
end

-- ── Slider ────────────────────────────────────────────────────
function W.slider(inst, s, parent_node)
    local id    = s.id or inst:_next_id("sld")
    local w     = s.w or 200
    local th    = s.h or inst.theme.slider_h
    local tr    = s.thumb_size or inst.theme.slider_r
    local x     = s._abs_x or s.x or 0
    local y     = s._abs_y or s.y or 0
    local min_v = s.min or 0
    local max_v = s.max or 100
    local val   = math.max(min_v, math.min(max_v, s.value or min_v))
    local pct   = (max_v > min_v) and (val - min_v) / (max_v - min_v) or 0

    local label_h = 0
    if s.label then
        local lbl = inst:_text(id .. "_label", "", v3(x, -y, 0),
            inst.theme.text_muted, nil, parent_node)
        gui.set_pivot(lbl, gui.PIVOT_NW)
        inst:_rich(lbl, s.label, TX.copy_opts({}, s))
        label_h = math.floor(26 * TX.scale(inst, s) + 0.5)
    end

    local track_top = y + label_h + tr - th * 0.5
    local track = inst:_box(id .. "_track", v3(x, -track_top, 0), v3(w, th, 0),
        s.track_color or inst.theme.slider_track, parent_node)
    fb(track, s.track_texture)

    -- Invisible marker at the track's far end: lets the input code measure the
    -- track's true on-screen span (see dgui_input.update_slider).
    -- The track has an NW pivot, so (w, 0) is its right edge.
    local edge = gui.new_box_node(v3(w, 0, 0), v3(1, 1, 0))
    gui.set_id(edge, id .. "_edge")
    gui.set_color(edge, v4(0, 0, 0, 0))
    gui.set_pivot(edge, gui.PIVOT_NW)
    gui.set_xanchor(edge, gui.ANCHOR_NONE)
    gui.set_yanchor(edge, gui.ANCHOR_NONE)
    gui.set_parent(edge, track, false)

    local fill = inst:_box(id .. "_fill", v3(0, 0, 0),
        v3(math.max(0, w * pct), th, 0),
        s.fill_color or inst.theme.slider_fill, track)

    local thumb = gui.new_box_node(v3(w * pct, -(th * 0.5), 0), v3(tr * 2, tr * 2, 0))
    gui.set_id(thumb, id .. "_thumb")
    gui.set_color(thumb, mk(s.thumb_color or inst.theme.primary))
    gui.set_pivot(thumb, gui.PIVOT_CENTER)
    gui.set_xanchor(thumb, gui.ANCHOR_NONE)
    gui.set_yanchor(thumb, gui.ANCHOR_NONE)
    gui.set_parent(thumb, track, false)
    fb(thumb, inst.theme.slider_idle_texture)

    local val_node = nil
    if s.show_value ~= false then
        val_node = inst:_text(id .. "_val", tostring(math.floor(val)),
            v3(w + 24, -(th * 0.5), 0), inst.theme.text_muted, nil, track)
        gui.set_pivot(val_node, gui.PIVOT_W)
    end

    inst:_store(id, "slider", track, s, {
        value           = val,
        min             = min_v,
        max             = max_v,
        step            = s.step or 0,
        pct             = pct,
        dragging        = false,
        drag_offset_x   = 0,
        track_w         = w,
        fill_node       = fill,
        thumb_node      = thumb,
        edge_marker     = edge,
        drag_offset_px  = 0,
        val_node        = val_node,
        idle_texture    = s.idle_texture,
        pressed_texture = s.pressed_texture,
    }, { w = w + 50, h = label_h + tr * 2 })
    return { w = w + 50, h = label_h + tr * 2 }
end

-- ── Checkbox ──────────────────────────────────────────────────
function W.checkbox(inst, s, parent_node)
    local id      = s.id or inst:_next_id("cb")
    local x       = s._abs_x or s.x or 0
    local y       = s._abs_y or s.y or 0
    local t       = inst.theme
    local sz      = s.size or t.check_size
    local checked = s.checked == true
    local topts   = TX.copy_opts({}, s)
    local sz_w    = s.label and (sz + 10 + math.floor(
        TX.visible_len(inst, s.label, topts) * 9 * TX.scale(inst, topts))) or sz

    -- Transparent container so box + label reflow as one unit
    local container = gui.new_box_node(v3(x, -y, 0), v3(sz_w, sz, 0))
    gui.set_id(container, id .. "_container")
    gui.set_color(container, v4(0, 0, 0, 0))
    gui.set_pivot(container, gui.PIVOT_NW)
    gui.set_xanchor(container, gui.ANCHOR_NONE)
    gui.set_yanchor(container, gui.ANCHOR_NONE)
    gui.set_parent(container, parent_node, false)

    local box = gui.new_box_node(v3(sz * 0.5, -sz * 0.5, 0), v3(sz, sz, 0))
    gui.set_id(box, id .. "_box")
    gui.set_color(box, mk(checked and t.check_bg_on or t.check_bg))
    gui.set_pivot(box, gui.PIVOT_CENTER)
    gui.set_xanchor(box, gui.ANCHOR_NONE)
    gui.set_yanchor(box, gui.ANCHOR_NONE)
    gui.set_parent(box, container, false)

    local mark = gui.new_text_node(v3(0, 0, 0.2), "✓")
    gui.set_id(mark, id .. "_mark")
    gui.set_color(mark, mk(t.check_mark))
    gui.set_font(mark, t.font)
    gui.set_pivot(mark, gui.PIVOT_CENTER)
    gui.set_xanchor(mark, gui.ANCHOR_NONE)
    gui.set_yanchor(mark, gui.ANCHOR_NONE)
    gui.set_parent(mark, box, false)
    gui.set_enabled(mark, checked)

    if s.label then
        local lbl = gui.new_text_node(v3(sz + 10, -sz * 0.5, 0), "")
        gui.set_id(lbl, id .. "_lbl")
        gui.set_color(lbl, mk(t.text))
        gui.set_font(lbl, t.font)
        gui.set_pivot(lbl, gui.PIVOT_W)
        gui.set_xanchor(lbl, gui.ANCHOR_NONE)
        gui.set_yanchor(lbl, gui.ANCHOR_NONE)
        gui.set_parent(lbl, container, false)
        inst:_rich(lbl, s.label, topts)
    end

    inst:_store(id, "checkbox", container, s,
        { checked = checked, mark = mark, box = box, pressed = false },
        { w = sz_w, h = sz })
    return { w = sz_w, h = sz }
end

-- ── Radio ─────────────────────────────────────────────────────
function W.radio(inst, s, parent_node)
    local id    = s.id or inst:_next_id("rd")
    local x     = s._abs_x or s.x or 0
    local y     = s._abs_y or s.y or 0
    local t     = inst.theme
    local opts  = s.options or {}
    local gap   = s.gap or 12
    local rsz   = s.size or t.radio_size
    local dotsz = s.dot_size or t.radio_dot_size
    local sel   = s.value or opts[1]

    local item_nodes = {}
    local total_h    = 0
    local radio_topts = TX.copy_opts({}, s)

    for i, opt in ipairs(opts) do
        local iy     = y + total_h
        local is_sel = (opt == sel)

        local outer_c = inst:_box(id .. "_out_" .. i, v3(x, -iy, 0), v3(rsz, rsz, 0),
            t.check_bg, parent_node)
        gui.set_pivot(outer_c, gui.PIVOT_CENTER)
        gui.set_position(outer_c, v3(x + rsz * 0.5, -(iy + rsz * 0.5), 0))

        local ring = gui.new_box_node(v3(0, 0, 0.05), v3(rsz - 4, rsz - 4, 0))
        gui.set_id(ring, id .. "_ring_" .. i)
        gui.set_color(ring, mk(is_sel and t.primary or t.check_bg))
        gui.set_pivot(ring, gui.PIVOT_CENTER)
        gui.set_xanchor(ring, gui.ANCHOR_NONE)
        gui.set_yanchor(ring, gui.ANCHOR_NONE)
        gui.set_parent(ring, outer_c, false)

        local dot = gui.new_box_node(v3(0, 0, 0.1), v3(dotsz, dotsz, 0))
        gui.set_id(dot, id .. "_dot_" .. i)
        gui.set_color(dot, mk(t.check_mark))
        gui.set_pivot(dot, gui.PIVOT_CENTER)
        gui.set_xanchor(dot, gui.ANCHOR_NONE)
        gui.set_yanchor(dot, gui.ANCHOR_NONE)
        gui.set_parent(dot, outer_c, false)
        gui.set_enabled(dot, is_sel)

        local lbl_n = inst:_text(id .. "_lbl_" .. i, "",
            v3(x + rsz + 10, -(iy + rsz * 0.5), 0), t.text, nil, parent_node)
        gui.set_pivot(lbl_n, gui.PIVOT_W)
        inst:_rich(lbl_n, tostring(opt), radio_topts)

        item_nodes[i] = {
            outer = outer_c, ring = ring, dot = dot, lbl = lbl_n,
            value = opt, pressed = false,
        }
        total_h = total_h + rsz + gap
    end

    inst:_store(id, "radio", parent_node, s,
        { selected = sel, item_nodes = item_nodes, options = opts },
        { w = s.w or 200, h = math.max(0, total_h - gap) })
    return { w = s.w or 200, h = math.max(0, total_h - gap) }
end

-- ── Buttongroup ───────────────────────────────────────────────
--  options = { "A", "B" }                                  (strings)
--          | { {value="a", label="Alpha", icon="ic_a"}, … } (tables)
--  direction = "horizontal" (default, wraps into rows)
--            | "vertical"   (one button per row, full width)
--  icon_pos  = "left" | "right" | "top"   (group default, per-item override)
function W.buttongroup(inst, s, parent_node)
    local id       = s.id or inst:_next_id("bg")
    local x        = s._abs_x or s.x or 0
    local y        = s._abs_y or s.y or 0
    local max_w    = s.w or 240
    local btn_h    = s.h or inst.theme.btngroup_h
    local t        = inst.theme
    local vertical = (s.direction == "vertical")

    -- Normalise options → items { value, label, icon, icon_pos }
    local items, opts = {}, {}
    for _, o in ipairs(s.options or {}) do
        local it
        if type(o) == "table" then
            local label = o.label
            if label == nil then label = o.icon and "" or tostring(o.value) end
            local value = o.value
            if value == nil then value = label end
            it = { value = value, label = label, icon = o.icon,
                icon_pos = o.icon_pos, texture = o.texture }
        else
            it = { value = o, label = tostring(o) }
        end
        items[#items + 1] = it
        opts[#opts + 1]   = it.value
    end
    local n_opts = #items
    if n_opts == 0 then return { w = max_w, h = btn_h } end

    local sel_val         = s.value
    if sel_val == nil then sel_val = opts[1] end
    local wrap            = (not vertical) and s.wrap ~= false
    local char_w          = s.char_width or 11
    local pad_x           = s.btn_padding or 20
    local gap             = s.btn_gap or 2
    local option_textures = s.option_textures or {}
    local isz             = s.icon_size or t.icon_size
    local igap            = s.icon_gap or t.icon_gap

    -- Natural width of each button
    local function natural_w(it)
        return IC.natural_width({
            text = it.label, icon = it.icon, icon_size = isz, gap = igap,
            icon_pos = it.icon_pos or s.icon_pos,
            rich = s.rich, text_scale = s.text_scale,
        }, char_w, pad_x, inst)
    end

    -- Group into rows (vertical: one item per row, full width)
    local rows = {}
    if vertical then
        for i, it in ipairs(items) do
            rows[#rows + 1] = { { item = it, w = max_w, idx = i } }
        end
    else
        local current_row, current_row_w = {}, 0
        for i, it in ipairs(items) do
            local bw     = s.btn_w or natural_w(it)
            local needed = current_row_w == 0 and bw or (current_row_w + gap + bw)
            if wrap and needed > max_w and #current_row > 0 then
                table.insert(rows, current_row)
                current_row, current_row_w = {}, 0
            end
            table.insert(current_row, { item = it, w = bw, idx = i })
            current_row_w = current_row_w == 0 and bw or (current_row_w + gap + bw)
        end
        if #current_row > 0 then table.insert(rows, current_row) end
    end

    local total_h = #rows * btn_h + (#rows - 1) * gap

    -- Outer border container
    local outer = gui.new_box_node(v3(x, -y, 0), v3(max_w, total_h, 0))
    gui.set_id(outer, id .. "_outer")
    gui.set_color(outer, mk(s.border_color or t.btngroup_border))
    gui.set_pivot(outer, gui.PIVOT_NW)
    gui.set_xanchor(outer, gui.ANCHOR_NONE)
    gui.set_yanchor(outer, gui.ANCHOR_NONE)
    gui.set_parent(outer, parent_node, false)
    fb(outer, inst.theme.btngroup_idle_texture)

    local btn_nodes = {}

    for row_i, row in ipairs(rows) do
        local row_y = -(row_i - 1) * (btn_h + gap)

        local row_content_w = 0
        for _, cell in ipairs(row) do row_content_w = row_content_w + cell.w end
        row_content_w = row_content_w + (#row - 1) * gap

        local extra_per_btn, extra_last = 0, 0
        if s.flex and not vertical then
            local avail     = max_w - (#row - 1) * gap
            local base_w    = math.floor(avail / #row)
            local remainder = avail - base_w * #row
            for _, cell in ipairs(row) do cell.w = base_w end
            row[#row].w = row[#row].w + remainder
        elseif (not vertical) and s.stretch_last_row ~= false and #row > 1 then
            local total_extra = max_w - row_content_w
            extra_per_btn = math.floor(total_extra / #row)
            extra_last    = total_extra - extra_per_btn * #row
        end

        local cursor_x = 0
        for col_i, cell in ipairs(row) do
            local bw     = cell.w + extra_per_btn + (col_i == #row and extra_last or 0)
            local it     = cell.item
            local opt    = it.value
            local i      = cell.idx
            local is_sel = (opt == sel_val)
            local bg_col = is_sel and t.btngroup_sel or t.btngroup_idle
            local fg_col = is_sel and t.btngroup_sel_fg or t.btngroup_idle_fg

            local btn = gui.new_box_node(
                v3(cursor_x + bw * 0.5, row_y - btn_h * 0.5, 0.1),
                v3(bw, btn_h, 0))
            gui.set_id(btn, id .. "_opt_" .. i)
            gui.set_color(btn, mk(bg_col))
            gui.set_pivot(btn, gui.PIVOT_CENTER)
            gui.set_xanchor(btn, gui.ANCHOR_NONE)
            gui.set_yanchor(btn, gui.ANCHOR_NONE)
            gui.set_parent(btn, outer, false)

            local opt_tex = option_textures[opt] or it.texture
            if opt_tex then fb(btn, opt_tex)
            elseif is_sel then fb(btn, s.sel_texture or inst.theme.btngroup_idle_texture)
            else            fb(btn, s.idle_texture or inst.theme.btngroup_idle_texture) end

            -- Separator: left edge (horizontal) / top edge (vertical)
            if vertical and row_i > 1 then
                local sep = gui.new_box_node(v3(0, btn_h * 0.5, 0.2), v3(bw, 1, 0))
                gui.set_id(sep, id .. "_sep_" .. i)
                gui.set_color(sep, mk(t.btngroup_border))
                gui.set_pivot(sep, gui.PIVOT_N)
                gui.set_xanchor(sep, gui.ANCHOR_NONE)
                gui.set_yanchor(sep, gui.ANCHOR_NONE)
                gui.set_parent(sep, btn, false)
            elseif (not vertical) and col_i > 1 then
                local sep = gui.new_box_node(v3(-bw * 0.5, 0, 0.2), v3(1, btn_h, 0))
                gui.set_id(sep, id .. "_sep_" .. i)
                gui.set_color(sep, mk(t.btngroup_border))
                gui.set_pivot(sep, gui.PIVOT_W)
                gui.set_xanchor(sep, gui.ANCHOR_NONE)
                gui.set_yanchor(sep, gui.ANCHOR_NONE)
                gui.set_parent(sep, btn, false)
            end

            -- Icon + label
            local content = IC.build(inst, btn, TX.copy_opts({
                id_prefix  = id .. "_o" .. i,
                w = bw, h = btn_h,
                text       = it.label,
                text_color = fg_col,
                icon       = it.icon,
                icon_pos   = it.icon_pos or s.icon_pos,
                icon_size  = isz,
                icon_color = s.icon_color,
                gap        = igap,
                align      = (vertical and s.align == "left") and "left" or nil,
                pad        = pad_x,
            }, s))

            btn_nodes[i] = {
                node         = btn,
                lbl          = content.lbl,
                icon         = content.icon,
                content      = content,
                value        = opt,
                w            = bw,
                idle_texture = s.idle_texture,
                sel_texture  = s.sel_texture,
                opt_texture  = opt_tex,
            }
            cursor_x = cursor_x + bw + gap
        end
    end

    inst:_store(id, "buttongroup", outer, s,
        { selected = sel_val, btn_nodes = btn_nodes, options = opts,
            vertical = vertical },
        { w = max_w, h = total_h })
    return { w = max_w, h = total_h }
end

return W