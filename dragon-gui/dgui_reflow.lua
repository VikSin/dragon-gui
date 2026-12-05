-- ============================================================
--  dragon-gui/dgui_reflow.lua
--  Layout-reflow functions called after visibility changes or
--  accordion toggling.  Kept in one place because several modules
--  need them (scrollview, accordion, set_visible, add).
-- ============================================================

local RF = {}

-- ── Scrollview ────────────────────────────────────────────────

local function _sv_apply_scroll(st)
    gui.set_position(st.content_node, vmath.vector3(0, st.scroll_y, 0))
    if st.sb_grip and st.max_scroll > 0 then
        local pct     = st.scroll_y / st.max_scroll
        local grip_sz = gui.get_size(st.sb_grip)
        local travel  = st.clip_h - grip_sz.y
        local gx      = gui.get_position(st.sb_grip).x
        gui.set_position(st.sb_grip, vmath.vector3(gx, -(travel * pct), 1))
    end
end
RF.sv_apply_scroll = _sv_apply_scroll

-- ── HStack ────────────────────────────────────────────────────

local function _x_for_left(node, left, w)
    local p = gui.get_pivot(node)
    if p == gui.PIVOT_CENTER or p == gui.PIVOT_N or p == gui.PIVOT_S then
        return left + w * 0.5
    elseif p == gui.PIVOT_E or p == gui.PIVOT_NE or p == gui.PIVOT_SE then
        return left + w
    end
    return left
end

local function _y_for_top(node, top, h)
    local p = gui.get_pivot(node)
    if p == gui.PIVOT_CENTER or p == gui.PIVOT_E or p == gui.PIVOT_W then
        return -(top + h * 0.5)
    elseif p == gui.PIVOT_S or p == gui.PIVOT_SE or p == gui.PIVOT_SW then
        return -(top + h)
    end
    return -top
end

function RF.sv_reflow(inst, sv_entry)
    local st  = sv_entry.state
    local pad = st.pad or 8
    local gap = st.gap or 8
    local bottom_pad = st.bottom_pad or pad
    local cursor        = pad
    local new_content_h = pad

    -- Recalculate clip_h from resolver if available (handles window resize)
    if st.h_resolver then
        local new_clip_h = st.h_resolver()
        if math.abs(new_clip_h - st.clip_h) > 0.5 then
            st.clip_h = new_clip_h
            -- Resize clip node
            local clip_sz = gui.get_size(st.clip_node)
            gui.set_size(st.clip_node, vmath.vector3(clip_sz.x, new_clip_h, 0))
            -- Resize scrollbar track
            if st.sb_bar then
                local bar_sz = gui.get_size(st.sb_bar)
                gui.set_size(st.sb_bar, vmath.vector3(bar_sz.x, new_clip_h, 0))
            end
        end
    end

    for _, cinfo in ipairs(st.child_ids or {}) do
        local child_entry = inst._nodes[cinfo.id]
        if child_entry then
            local np = gui.get_position(child_entry.node)
            if child_entry.visible then
                local y = _y_for_top(child_entry.node, cursor, child_entry.size.h)
                gui.set_position(child_entry.node, vmath.vector3(np.x, y, np.z))
                cursor        = cursor + child_entry.size.h + gap
                new_content_h = new_content_h + child_entry.size.h + gap
            else
                gui.set_position(child_entry.node, vmath.vector3(np.x, -99999, np.z))
            end
        end
    end

    -- Add bottom padding for comfortable scrolling
    new_content_h = new_content_h + bottom_pad

    local raw_h    = new_content_h
    local visual_h = math.max(raw_h, st.clip_h)

    st.content_h  = raw_h
    st.max_scroll = math.max(0, raw_h - st.clip_h)
    st.scroll_y   = math.min(st.scroll_y, st.max_scroll)

    gui.set_size(st.content_node, vmath.vector3(
    gui.get_size(st.content_node).x, visual_h, 0))

    if st.sb_grip then
        local grip_h = math.max(24, (st.clip_h / math.max(raw_h, 1)) * st.clip_h)
        gui.set_size(st.sb_grip, vmath.vector3(
        gui.get_size(st.sb_grip).x, grip_h, 0))
    end
    _sv_apply_scroll(st)
end

-- ── VStack ────────────────────────────────────────────────────

function RF.vstack_reflow(inst, vs_entry)
    local st     = vs_entry.state
    local pad    = st.pad or 0
    local gap    = st.gap or 8
    local cursor = pad
    local new_h  = pad

    for _, cinfo in ipairs(st.child_ids or {}) do
        local child_entry = inst._nodes[cinfo.id]
        if child_entry then
            local np = gui.get_position(child_entry.node)
            if child_entry.visible then
                local y = _y_for_top(child_entry.node, cursor, child_entry.size.h)
                gui.set_position(child_entry.node, vmath.vector3(np.x, y, np.z))
                cursor = cursor + child_entry.size.h + gap
                new_h  = new_h  + child_entry.size.h + gap
            else
                gui.set_position(child_entry.node, vmath.vector3(np.x, -99999, np.z))
            end
        end
    end

    local total_h = math.max(0, new_h - gap + pad)
    gui.set_size(vs_entry.node, vmath.vector3(
        gui.get_size(vs_entry.node).x, total_h, 0))
    vs_entry.size.h = total_h
end


function RF.hstack_reflow(inst, hs_entry)
    local st     = hs_entry.state
    local pad    = st.pad or 0
    local gap    = st.gap or 8
    local cursor = pad
    local new_w  = pad

    for _, cinfo in ipairs(st.child_ids or {}) do
        local child_entry = inst._nodes[cinfo.id]
        if child_entry then
            local np = gui.get_position(child_entry.node)
            if child_entry.visible then
                local x = _x_for_left(child_entry.node, cursor, child_entry.size.w)
                gui.set_position(child_entry.node, vmath.vector3(x, np.y, np.z))
                cursor = cursor + child_entry.size.w + gap
                new_w  = new_w  + child_entry.size.w + gap
            else
                gui.set_position(child_entry.node, vmath.vector3(99999, np.y, np.z))
            end
        end
    end

    local total_w = math.max(0, new_w - gap + pad)
    gui.set_size(hs_entry.node, vmath.vector3(
        total_w, gui.get_size(hs_entry.node).y, 0))
    hs_entry.size.w = total_w
end

-- ── Accordion section ─────────────────────────────────────────
-- Forward-declare so accordion_section_reflow and
-- accordion_relayout can reference each other.
local _accordion_relayout

function RF.accordion_section_reflow(inst, ac_entry, sec_id)
    local st  = ac_entry.state
    local sec = st.sections[sec_id]
    if not sec then return end

    local pad       = sec.pad or 10
    local child_gap = sec.child_gap or 10
    local cursor    = pad
    local max_h     = pad

    for _, cinfo in ipairs(sec.child_ids or {}) do
        local child_entry = inst._nodes[cinfo.id]
        if child_entry then
            local np = gui.get_position(child_entry.node)
            if child_entry.visible then
                local y = _y_for_top(child_entry.node, cursor, child_entry.size.h)
                gui.set_position(child_entry.node, vmath.vector3(np.x, y, np.z))
                cursor = cursor + child_entry.size.h + child_gap
                max_h  = cursor
            else
                gui.set_position(child_entry.node, vmath.vector3(np.x, -99999, np.z))
            end
        end
    end

    local new_h = math.max(max_h - child_gap + pad, pad)
    sec.content_h = new_h
    gui.set_size(sec.content, vmath.vector3(sec.w, new_h, 0))
    _accordion_relayout(ac_entry)
end

_accordion_relayout = function(entry)
    local st  = entry.state
    local hh  = st.bar_h or entry.schema.header_height or 40
    local offset = 0

    for _, sec_id in ipairs(st.section_order) do
        local sec = st.sections[sec_id]
        gui.set_position(sec.bar, vmath.vector3(
            st.w * 0.5, -(offset + hh * 0.5), 0.1))
        offset = offset + hh + st.gap
        gui.set_position(sec.content, vmath.vector3(0, -offset, 0))
        if sec.is_open then offset = offset + sec.content_h + st.gap end
    end

    st.total_h = offset
    gui.set_size(entry.node, vmath.vector3(st.w, st.total_h, 0))
    entry.size.h = st.total_h
end

RF.accordion_relayout = _accordion_relayout

-- ── Parent-container finder ───────────────────────────────────
-- Returns: widget_type, container_id, container_entry [, sec_id]
function RF.find_parent_container(inst, target_id)
    for id, entry in pairs(inst._nodes) do
        local wt = entry.widget_type
        if wt == "scrollview" or wt == "vstack" or wt == "hstack" then
            for _, cinfo in ipairs(entry.state.child_ids or {}) do
                if cinfo.id == target_id then
                    return wt, id, entry
                end
            end
        end
    end
    for ac_id, ac_entry in pairs(inst._nodes) do
        if ac_entry.widget_type == "accordion" then
            for _, sec_id in ipairs(ac_entry.state.section_order or {}) do
                local sec = ac_entry.state.sections[sec_id]
                for _, cinfo in ipairs(sec.child_ids or {}) do
                    if cinfo.id == target_id then
                        return "accordion", ac_id, ac_entry, sec_id
                    end
                end
            end
        end
    end
    return nil
end

return RF
