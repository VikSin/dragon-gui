-- ============================================================
--  dragon-gui/dgui_header.lua
--  Header bar: title, close button, left/right extra buttons,
--  drag handle.
--  Loaded by dragon-gui and mixed into the instance (M).
-- ============================================================

local H   = require("dragon-gui.dgui_helpers")
local A   = require("dragon-gui.dgui_anim")
local v3  = H.v3
local v4  = H.v4
local mk  = H.mk_color
local dim = H.dim_color
local fb  = H.try_flipbook
local IC  = require("dragon-gui.dgui_icon")
local TX  = require("dragon-gui.dgui_text")

local Header = {}

-- ── Build ─────────────────────────────────────────────────────
function Header.build(inst, options)
    local t   = inst.theme
    local hw  = gui.get_size(inst._root).x
    local hh  = options.header_height or t.header_h

    -- Bar background
    local bar = gui.new_box_node(v3(0, 0, 0.1), v3(hw, hh, 0))
    gui.set_id(bar, "dgui_header_bar")
    gui.set_color(bar, mk(options.header_color or t.header_bg))
    fb(bar, options.header_texture)
    gui.set_pivot(bar, gui.PIVOT_NW)
    gui.set_xanchor(bar, gui.ANCHOR_NONE)
    gui.set_yanchor(bar, gui.ANCHOR_NONE)
    gui.set_parent(bar, inst._root, false)

    -- Bottom border line
    local border_line = gui.new_box_node(v3(0, -hh, 0.01), v3(hw, 2, 0))
    gui.set_id(border_line, "dgui_header_border")
    gui.set_color(border_line, mk(t.header_border))
    gui.set_pivot(border_line, gui.PIVOT_NW)
    gui.set_xanchor(border_line, gui.ANCHOR_NONE)
    gui.set_yanchor(border_line, gui.ANCHOR_NONE)
    gui.set_parent(border_line, bar, false)

    local show_close  = options.close_button ~= false
    local cbtn_sz     = options.close_button_size or math.max(32, hh - 16)
    local btn_gap     = options.button_gap or 4
    local extra_btns  = options.buttons or {}

    local left_btns, right_btns = {}, {}
    for _, bdef in ipairs(extra_btns) do
        if bdef.side == "left" then table.insert(left_btns,  bdef)
        else                        table.insert(right_btns, bdef) end
    end

    -- ── Internal: lay out a list of button defs into a zone ──
    local function layout_buttons(defs, side_x, side_w)
        local nodes = {}
        local total_flex = 0
        for _, bdef in ipairs(defs) do total_flex = total_flex + (bdef.flex or 1) end
        local unit = (side_w - btn_gap * math.max(0, #defs - 1)) / math.max(total_flex, 1)
        local used_x = side_x

        for i, bdef in ipairs(defs) do
            local bw = math.floor(unit * (bdef.flex or 1))
            local ebtn = gui.new_box_node(
                v3(used_x + bw * 0.5, -hh * 0.5, 0.01), v3(bw, hh - (bdef.margin_h or 4), 0))
            local ebtn_id = "dgui_header_btn_" .. (bdef.id or i)
            gui.set_id(ebtn, ebtn_id)
            gui.set_color(ebtn, mk(bdef.color or t.primary))
            fb(ebtn, bdef.texture)
            gui.set_pivot(ebtn, gui.PIVOT_CENTER)
            gui.set_xanchor(ebtn, gui.ANCHOR_NONE)
            gui.set_yanchor(ebtn, gui.ANCHOR_NONE)
            gui.set_parent(ebtn, bar, false)

            local content = nil
            if not bdef.texture then
                content = IC.build(inst, ebtn, TX.copy_opts({
                    id_prefix  = ebtn_id,              -- text id = ebtn_id.."_lbl"
                    w = bw, h = hh,
                    text       = bdef.label or "",
                    text_color = bdef.label_color or "#ffffff",
                    icon       = bdef.icon,
                    icon_pos   = bdef.icon_pos,
                    icon_size  = bdef.icon_size or 24,
                    icon_color = bdef.icon_color,
                }, bdef))
            end

            if i > 1 then
                local sep = gui.new_box_node(v3(-bw * 0.5, 0, 0.01), v3(1, hh, 0))
                gui.set_id(sep, ebtn_id .. "_sep")
                gui.set_color(sep, mk(t.header_border))
                gui.set_pivot(sep, gui.PIVOT_W)
                gui.set_xanchor(sep, gui.ANCHOR_NONE)
                gui.set_yanchor(sep, gui.ANCHOR_NONE)
                gui.set_parent(sep, ebtn, false)
            end

            table.insert(nodes, {
                node     = ebtn,
                content  = content,
                def      = bdef,
                pressed  = false,
                orig_col = mk(bdef.color or t.primary),
            })
            used_x = used_x + bw + btn_gap
        end
        return nodes
    end

    -- ── Zone widths ───────────────────────────────────────────
    local margin = 8
    local bmin   = options.button_min_w or 90   -- width each header button asks for
    local close_w = show_close and (cbtn_sz + btn_gap) or 0
    local left_zone_w, right_zone_w

    if #left_btns > 0 and #right_btns == 0 and not show_close and not options.title then
        left_zone_w  = hw;  right_zone_w = 0
    elseif #left_btns > 0 and (#right_btns > 0 or show_close) and not options.title then
        left_zone_w  = math.floor(hw * 0.5) - btn_gap
        right_zone_w = hw - left_zone_w - btn_gap
    else
        left_zone_w  = (#left_btns  > 0) and math.min(hw * 0.35, #left_btns  * bmin) or 0
        right_zone_w = close_w + (#right_btns > 0 and math.min(hw * 0.35, #right_btns * bmin) or 0)
    end

    -- ── Build button lists ────────────────────────────────────
    local extra_nodes = {}
    if #left_btns > 0 and left_zone_w > 0 then
        for _, n in ipairs(layout_buttons(left_btns, margin, left_zone_w - margin)) do
            table.insert(extra_nodes, n)
        end
    end
    local right_start = hw - right_zone_w
    if #right_btns > 0 then
        for _, n in ipairs(layout_buttons(right_btns,
            right_start + margin * 0.5,
            right_zone_w - close_w - margin)) do
            table.insert(extra_nodes, n)
        end
    end

    -- ── Close button ──────────────────────────────────────────
    local close_btn      = nil
    local close_orig_col = mk(options.close_button_color or t.danger)
    if show_close then
        local cx = hw - cbtn_sz - margin
        close_btn = gui.new_box_node(
            v3(cx + cbtn_sz * 0.5, -hh * 0.5, 0.01), v3(cbtn_sz, hh - 4, 0))
        gui.set_id(close_btn, "dgui_header_close")
        gui.set_color(close_btn, close_orig_col)
        fb(close_btn, options.close_button_texture)
        gui.set_pivot(close_btn, gui.PIVOT_CENTER)
        gui.set_xanchor(close_btn, gui.ANCHOR_NONE)
        gui.set_yanchor(close_btn, gui.ANCHOR_NONE)
        gui.set_parent(close_btn, bar, false)

        local xlbl = gui.new_text_node(v3(0, 0, 0.01), "x")
        gui.set_id(xlbl, "dgui_header_close_lbl")
        gui.set_color(xlbl, mk("#ffffff"))
        gui.set_font(xlbl, t.font)
        gui.set_pivot(xlbl, gui.PIVOT_CENTER)
        gui.set_xanchor(xlbl, gui.ANCHOR_NONE)
        gui.set_yanchor(xlbl, gui.ANCHOR_NONE)
        gui.set_parent(xlbl, close_btn, false)
        if options.close_button_texture then gui.set_enabled(xlbl, false) end
    end

    -- ── Title ─────────────────────────────────────────────────
    local title_node, title_opts, title_raw = nil, nil, nil
    if options.title and options.title ~= "" then
        local align = options.title_align or "left"
        local zone_start = left_zone_w + margin
        local zone_end   = hw - right_zone_w - margin
        local tx, tpiv
        if align == "center" then
            tx = (zone_start + zone_end) * 0.5; tpiv = gui.PIVOT_CENTER
        elseif align == "right" then
            tx = zone_end;                        tpiv = gui.PIVOT_E
        else
            tx = zone_start;                      tpiv = gui.PIVOT_W
        end
        title_node = gui.new_text_node(v3(tx, -hh * 0.5, 0.01), "")
        gui.set_id(title_node, "dgui_header_title")
        gui.set_color(title_node, mk(options.header_text_color or t.header_text))
        gui.set_font(title_node, t.font)
        gui.set_pivot(title_node, tpiv)
        gui.set_xanchor(title_node, gui.ANCHOR_NONE)
        gui.set_yanchor(title_node, gui.ANCHOR_NONE)
        gui.set_parent(title_node, bar, false)
        -- title_rich, title_text_style, title_text_scale, title_leading, …
        title_opts = TX.copy_opts({}, options, "title_")
        title_raw  = options.title
        TX.style_node(inst, title_node, title_opts)
        TX.set(inst, title_node, title_raw, title_opts)
    end

    inst._header = {
        bar            = bar,
        title          = title_node,
        title_opts     = title_opts,
        title_raw      = title_raw,
        close_btn      = close_btn,
        extra_btns     = extra_nodes,
        dragging       = false,
        drag_offset_x  = 0,
        drag_offset_y  = 0,
        close_pressed  = false,
        close_orig_col = close_orig_col,
    }
end

-- ── Public setters ────────────────────────────────────────────
function Header.set_visible(inst, v)
    if inst._header then gui.set_enabled(inst._header.bar, v) end
end

function Header.set_title(inst, text)
    if inst._header and inst._header.title then
        inst._header.title_raw = text
        TX.set(inst, inst._header.title, text, inst._header.title_opts)
    end
end

-- ── Input: header drag + extra-button taps ────────────────────
-- Called from dgui_input. Returns true if consumed.
function Header.on_input(inst, ax, ay, gax, gay, action)
    if not inst._header then return false end
    local hdr = inst._header
    if not gui.is_enabled(hdr.bar) then return false end

    local consumed = false

    -- Extra buttons
    for _, eb in ipairs(hdr.extra_btns or {}) do
        if gui.pick_node(eb.node, ax, ay) then
            if action.pressed then
                eb.pressed = true
                A.tap(eb.node, inst.theme)
                gui.animate(eb.node, "color",
                    dim(eb.def.color or inst.theme.primary, 0.75),
                    gui.EASING_LINEAR, 0.06, 0)
                consumed = true
            elseif action.released and eb.pressed then
                eb.pressed = false
                gui.animate(eb.node, "color", eb.orig_col, gui.EASING_LINEAR, 0.1, 0)
                if eb.def.on_click then eb.def.on_click(eb.def.id) end
                consumed = true
            end
        elseif action.released and eb.pressed then
            eb.pressed = false
            gui.animate(eb.node, "color", eb.orig_col, gui.EASING_LINEAR, 0.1, 0)
        end
    end

    -- Drag
    if inst._options.draggable ~= false then
        if not consumed and gui.pick_node(hdr.bar, ax, ay) and action.pressed then
            hdr.dragging      = true
            local rp          = gui.get_position(inst._root)
            hdr.drag_offset_x = gax - rp.x
            hdr.drag_offset_y = gay - rp.y
            consumed = true
        end
        if hdr.dragging then
            consumed = true
            local root_sz = gui.get_size(inst._root)
            local cw = inst._gui_w
            local ch = inst._gui_h
            local cx = math.max(0, math.min(cw - root_sz.x, gax - hdr.drag_offset_x))
            local cy = math.max(root_sz.y, math.min(ch, gay - hdr.drag_offset_y))
            gui.set_position(inst._root, vmath.vector3(cx, cy, 0))
            if action.released then hdr.dragging = false end
        end
    end

    return consumed
end

return Header