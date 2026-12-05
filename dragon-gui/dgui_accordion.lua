-- ============================================================
--  dragon-gui/dgui_accordion.lua
--  Accordion widget: collapsible sections, single-open mode,
--  per-section and global bar/content textures.
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local RF = require("dragon-gui.dgui_reflow")
local v3 = H.v3
local v4 = H.v4
local mk = H.mk_color
local fb = H.try_flipbook
local IC = require("dragon-gui.dgui_icon")
local TX = require("dragon-gui.dgui_text")

local AC = {}

function AC.build(inst, s, parent_node)
    local id  = s.id or inst:_next_id("ac")
    local w   = s.w or 300
    local x   = s._abs_x or s.x or 0
    local y   = s._abs_y or s.y or 0
    local gap = s.gap or 4
    local t   = inst.theme
    local hh  = t.accordion_h

    -- Transparent container so the whole accordion can be moved as one unit
    local container = gui.new_box_node(v3(x, -y, 0), v3(w, 10, 0))
    gui.set_id(container, id .. "_container")
    gui.set_color(container, v4(0, 0, 0, 0))
    gui.set_pivot(container, gui.PIVOT_NW)
    gui.set_xanchor(container, gui.ANCHOR_NONE)
    gui.set_yanchor(container, gui.ANCHOR_NONE)
    gui.set_parent(container, parent_node, false)

    local section_data  = {}
    local section_order = {}
    local total_h       = 0
    local initial_active = nil

    for i, sec in ipairs(s.sections or {}) do
        local sec_id  = sec.id or (id .. "_sec_" .. i)
        local is_open = sec.open == true
        if is_open and not initial_active then initial_active = sec_id end

        -- Bar background
        local bar_col = is_open and t.accordion_bg_open or t.accordion_bg
        local bar = gui.new_box_node(
            v3(w * 0.5, -(total_h + hh * 0.5), 0.1), v3(w, hh, 0))
        gui.set_id(bar, sec_id .. "_bar")
        gui.set_color(bar, mk(bar_col))
        fb(bar, is_open
            and (sec.bar_open_texture or s.bar_open_texture)
            or  (sec.bar_idle_texture or s.bar_idle_texture))
        gui.set_pivot(bar, gui.PIVOT_CENTER)
        gui.set_xanchor(bar, gui.ANCHOR_NONE)
        gui.set_yanchor(bar, gui.ANCHOR_NONE)
        gui.set_parent(bar, container, false)

        -- Bottom border on bar
        local bline = gui.new_box_node(v3(0, -hh, 0), v3(w, 1, 0))
        gui.set_id(bline, sec_id .. "_bline")
        gui.set_color(bline, mk(t.accordion_border))
        gui.set_pivot(bline, gui.PIVOT_NW)
        gui.set_xanchor(bline, gui.ANCHOR_NONE)
        gui.set_yanchor(bline, gui.ANCHOR_NONE)
        gui.set_parent(bline, bar, false)

        -- Title (+ optional icon): sec.icon, sec.icon_pos, sec.icon_size
        -- Text options: accordion-level title_rich / title_text_style / …
        -- and per-section rich / text_style / text_scale / …
        local title_c = IC.build(inst, bar, TX.copy_opts(TX.copy_opts({
            id_prefix  = sec_id .. "_title",
            w = w, h = hh,
            text       = sec.title or "Section",
            text_color = sec.title_color or t.accordion_text,
            icon       = sec.icon,
            icon_pos   = sec.icon_pos,
            icon_size  = sec.icon_size or 28,
            icon_color = sec.icon_color,
            align      = "left",
            pad        = 16,
        }, s, "title_"), sec))

        -- Arrow indicator
        local arrow_n = gui.new_text_node(v3(w * 0.5 - 20, 0, 0.2), is_open and "v" or ">")
        gui.set_id(arrow_n, sec_id .. "_arrow")
        gui.set_color(arrow_n, mk(t.text_muted))
        gui.set_font(arrow_n, t.font)
        gui.set_pivot(arrow_n, gui.PIVOT_CENTER)
        gui.set_xanchor(arrow_n, gui.ANCHOR_NONE)
        gui.set_yanchor(arrow_n, gui.ANCHOR_NONE)
        gui.set_parent(arrow_n, bar, false)

        total_h = total_h + hh + gap

        -- Content panel
        local pad       = sec.padding   or 10
        local child_gap = sec.child_gap or 10

        local content = gui.new_box_node(v3(0, -total_h, 0), v3(w, 10, 0))
        gui.set_id(content, sec_id .. "_content")
        gui.set_color(content, mk(sec.content_color or t.surface2))
        fb(content, sec.content_texture or s.content_texture)
        gui.set_pivot(content, gui.PIVOT_NW)
        gui.set_xanchor(content, gui.ANCHOR_NONE)
        gui.set_yanchor(content, gui.ANCHOR_NONE)
        gui.set_parent(content, container, false)

        -- Build section children
        local cc    = pad
        local max_h = pad
        local section_child_ids = {}

        for _, child in ipairs(sec.children or {}) do
            child._abs_x = pad + (child.x or 0)
            child._abs_y = cc  + (child.y or 0)
            if not child.id then child.id = inst:_next_id("ac_child") end
            local sz = inst:_build(child, content)
            local e = inst._nodes[child.id]
            if e and e.node then
                local p = gui.get_pivot(e.node)
                local np = gui.get_position(e.node)
                local want_top = cc + (child.y or 0)
                local top_y = -want_top
                if p == gui.PIVOT_CENTER or p == gui.PIVOT_E or p == gui.PIVOT_W then
                    top_y = -(want_top + sz.h * 0.5)
                elseif p == gui.PIVOT_S or p == gui.PIVOT_SE or p == gui.PIVOT_SW then
                    top_y = -(want_top + sz.h)
                end
                if math.abs(top_y - np.y) > 0.5 then
                    gui.set_position(e.node, v3(np.x, top_y, np.z))
                end
            end
            table.insert(section_child_ids, { id = child.id, gap = child_gap })
            cc    = cc + sz.h + child_gap
            max_h = cc
        end

        local content_h_measured = math.max(max_h - child_gap + pad, pad)
        gui.set_size(content, v3(w, content_h_measured, 0))
        gui.set_enabled(content, is_open)

        if is_open then total_h = total_h + content_h_measured + gap end

        section_data[sec_id] = {
            bar              = bar,
            content          = content,
            arrow            = arrow_n,
            title            = title_c,
            content_h        = content_h_measured,
            is_open          = is_open,
            pressed          = false,
            child_ids        = section_child_ids,
            pad              = pad,
            child_gap        = child_gap,
            w                = w,
            bar_idle_texture = sec.bar_idle_texture or s.bar_idle_texture,
            bar_open_texture = sec.bar_open_texture or s.bar_open_texture,
        }
        table.insert(section_order, sec_id)
    end

    gui.set_size(container, v3(w, total_h, 0))

    inst:_store(id, "accordion", container, s, {
        sections       = section_data,
        section_order  = section_order,
        active_section = initial_active,
        x = 0, y = 0, w = w, gap = gap,
        total_h        = total_h,
        bar_h          = hh,   -- stored so accordion_relayout never needs theme
    }, { w = w, h = total_h })
    return { w = w, h = total_h }
end

return AC
