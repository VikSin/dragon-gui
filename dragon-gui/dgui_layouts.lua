-- ============================================================
--  dragon-gui/dgui_layouts.lua
--  Stack layout containers: vstack (vertical) and hstack
--  (horizontal).  Both support background_color / background_texture.
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local v3 = H.v3
local v4 = H.v4
local mk = H.mk_color
local fb = H.try_flipbook

local Layouts = {}

-- ── VStack ────────────────────────────────────────────────────
function Layouts.vstack(inst, s, parent_node)
    local id  = s.id or inst:_next_id("vstack")
    local gap = s.gap or 8
    local px  = s.padding_x or s.padding or 0
    local py  = s.padding_y or s.padding or 0
    local x   = s._abs_x or s.x or 0
    local y   = s._abs_y or s.y or 0

    local container = gui.new_box_node(v3(x, -y, 0), v3(s.w or 0, s.h or 0, 0))
    gui.set_id(container, id .. "_container")
    gui.set_color(container, s.background_color and mk(s.background_color) or v4(0,0,0,0))
    fb(container, s.background_texture)
    gui.set_pivot(container, gui.PIVOT_NW)
    gui.set_xanchor(container, gui.ANCHOR_NONE)
    gui.set_yanchor(container, gui.ANCHOR_NONE)
    gui.set_parent(container, parent_node, false)

    local child_ids = {}
    local cur = py
    local mw  = 0

    for _, child in ipairs(s.children or {}) do
        child._abs_x = px + (child.x or 0)
        child._abs_y = (child.y or 0) + cur
        if not child.id then child.id = inst:_next_id("vs_child") end
        local sz = inst:_build(child, container)
        -- Normalize top edge to cursor (handles center-pivot widgets)
        local e = inst._nodes[child.id]
        if e and e.node then
            local p = gui.get_pivot(e.node)
            local np = gui.get_position(e.node)
            local want_top = cur + (child.y or 0)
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
        table.insert(child_ids, { id = child.id, gap = gap })
        cur = cur + sz.h + gap
        if sz.w > mw then mw = sz.w end
    end

    local total_h = math.max(0, cur - gap + py)
    local total_w = s.w or (mw + px * 2)
    gui.set_size(container, v3(total_w, total_h, 0))

    inst:_store(id, "vstack", container, s, {
        child_ids = child_ids, pad = py, gap = gap, pad_x = px,
    }, { w = total_w, h = total_h })
    return { w = total_w, h = total_h }
end

-- ── HStack ────────────────────────────────────────────────────
function Layouts.hstack(inst, s, parent_node)
    local id  = s.id or inst:_next_id("hstack")
    local gap = s.gap or 8
    local px  = s.padding_x or s.padding or 0
    local py  = s.padding_y or s.padding or 0
    local x   = s._abs_x or s.x or 0
    local y   = s._abs_y or s.y or 0

    local container = gui.new_box_node(v3(x, -y, 0), v3(s.w or 0, s.h or 0, 0))
    gui.set_id(container, id .. "_container")
    gui.set_color(container, s.background_color and mk(s.background_color) or v4(0,0,0,0))
    fb(container, s.background_texture)
    gui.set_pivot(container, gui.PIVOT_NW)
    gui.set_xanchor(container, gui.ANCHOR_NONE)
    gui.set_yanchor(container, gui.ANCHOR_NONE)
    gui.set_parent(container, parent_node, false)

    local child_ids = {}
    local cur = px
    local mh  = 0

    for _, child in ipairs(s.children or {}) do
        child._abs_x = (child.x or 0) + cur
        child._abs_y = py + (child.y or 0)
        if not child.id then child.id = inst:_next_id("hs_child") end
        local sz = inst:_build(child, container)
        -- Normalize left edge to cursor (handles center-pivot widgets like buttons)
        local e = inst._nodes[child.id]
        if e and e.node then
            local p = gui.get_pivot(e.node)
            local np = gui.get_position(e.node)
            local want_left = cur + (child.x or 0)
            local left = want_left
            if p == gui.PIVOT_CENTER or p == gui.PIVOT_N or p == gui.PIVOT_S then
                left = want_left + sz.w * 0.5
            elseif p == gui.PIVOT_E or p == gui.PIVOT_NE or p == gui.PIVOT_SE then
                left = want_left + sz.w
            end
            if math.abs(left - np.x) > 0.5 then
                gui.set_position(e.node, v3(left, np.y, np.z))
            end
        end
        table.insert(child_ids, { id = child.id, gap = gap })
        cur = cur + sz.w + gap
        if sz.h > mh then mh = sz.h end
    end

    local total_w = math.max(0, cur - gap + px)
    local total_h = s.h or (mh + py * 2)
    gui.set_size(container, v3(total_w, total_h, 0))

    inst:_store(id, "hstack", container, s, {
        child_ids = child_ids, pad = px, gap = gap, pad_y = py,
    }, { w = total_w, h = total_h })
    return { w = total_w, h = total_h }
end

return Layouts
