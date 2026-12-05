-- ============================================================
--  dragon-gui/dgui_scrollview.lua
--  Scrollview widget with stencil clipping and optional
--  scrollbar.  Supports h_reserved (virtual GUI units) for
--  automatic height that adapts to available canvas space.
--
--  Window-aware dynamic height
--  - h_reserved now subtracts from ACTUAL window height, not design canvas
--  - Clip height auto-adjusts on window resize
--  - Bottom padding support for comfortable scrolling
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local v3 = H.v3
local v4 = H.v4
local mk = H.mk_color
local fb = H.try_flipbook

local SV = {}

function SV.build(inst, s, parent_node)
    local id       = s.id or inst:_next_id("sv")
    local w        = s.w or 200

    -- ── Height resolver ───────────────────────────────────────
    -- h_reserved is expressed in virtual GUI units.
    -- We calculate against the ACTUAL window size, not design canvas,
    -- so scrollviews work correctly on any device resolution.
    local function resolve_h()
        if type(s.h) == "function" then
            return math.max(50, s.h())
        elseif s.h_reserved ~= nil then
            -- Use actual window height in virtual units
            local win_h = H.window_virtual_height(inst)
            -- Subtract header and any reserved space
            local reserved = inst._header_h + s.h_reserved
            return math.max(50, win_h - reserved)
        elseif type(s.h) == "number" then
            -- Even fixed numbers should be clamped to window size
            local win_h = H.window_virtual_height(inst)
            return math.max(50, math.min(s.h, win_h - inst._header_h - 20))
        else
            -- Default: fill available window space minus header
            local win_h = H.window_virtual_height(inst)
            return math.max(50, win_h - inst._header_h - 100)
        end
    end
    local h = resolve_h()

    local x        = s._abs_x or s.x or 0
    local y        = s._abs_y or s.y or 0
    local gap      = s.gap or 8
    local show_bar = s.show_scrollbar ~= false
    local bottom_pad = s.bottom_padding or s.padding or 8

    -- Clip (stencil) node
    local clip = inst:_box(id .. "_clip", v3(x, -y, 0), v3(w, h, 0),
    s.background_color or inst.theme.surface, parent_node)
    fb(clip, s.background_texture)
    gui.set_clipping_mode(clip, gui.CLIPPING_MODE_STENCIL)
    gui.set_clipping_visible(clip, true)
    gui.set_clipping_inverted(clip, false)

    -- Content container (scrolls inside clip)
    local content = gui.new_box_node(v3(0, 0, 0), v3(w, h, 0))
    gui.set_id(content, id .. "_content")
    gui.set_color(content, v4(0, 0, 0, 0))
    gui.set_pivot(content, gui.PIVOT_NW)
    gui.set_xanchor(content, gui.ANCHOR_NONE)
    gui.set_yanchor(content, gui.ANCHOR_NONE)
    gui.set_parent(content, clip, false)

    -- Build children
    local child_ids = {}
    local pad       = s.padding or 8
    local cursor    = pad
    local content_h = pad

    for _, child in ipairs(s.children or {}) do
        child._abs_x = pad + (child.x or 0)
        child._abs_y = (child.y or 0) + cursor
        if not child.id then child.id = inst:_next_id("sv_child") end
        local sz = inst:_build(child, content)
        table.insert(child_ids, { id = child.id, gap = gap })
        cursor    = cursor + sz.h + gap
        content_h = content_h + sz.h + gap
    end

    -- Add bottom padding for comfortable scrolling
    content_h = content_h + bottom_pad

    local raw_content_h    = content_h
    local visual_content_h = math.max(raw_content_h, h)
    gui.set_size(content, v3(w, visual_content_h, 0))

    -- Scrollbar
    local sb_bar, sb_grip = nil, nil
    if show_bar then
        local bw = inst.theme.scrollbar_w
        sb_bar = gui.new_box_node(v3(w - bw, 0, 0.5), v3(bw, h, 0))
        gui.set_id(sb_bar, id .. "_sb_bar")
        gui.set_color(sb_bar, mk(inst.theme.scrollbar_bg))
        gui.set_pivot(sb_bar, gui.PIVOT_NW)
        gui.set_xanchor(sb_bar, gui.ANCHOR_NONE)
        gui.set_yanchor(sb_bar, gui.ANCHOR_NONE)
        gui.set_parent(sb_bar, clip, false)

        local grip_h = math.max(24, (h / math.max(content_h, 1)) * h)
        sb_grip = gui.new_box_node(v3(w - bw, 0, 1), v3(bw, grip_h, 0))
        gui.set_id(sb_grip, id .. "_sb_grip")
        gui.set_color(sb_grip, mk(inst.theme.scrollbar_fg))
        gui.set_pivot(sb_grip, gui.PIVOT_NW)
        gui.set_xanchor(sb_grip, gui.ANCHOR_NONE)
        gui.set_yanchor(sb_grip, gui.ANCHOR_NONE)
        gui.set_parent(sb_grip, clip, false)
    end

    inst:_store(id, "scrollview", clip, s, {
        scroll_y          = 0,
        content_h         = raw_content_h,
        clip_h            = h,
        max_scroll        = math.max(0, raw_content_h - h),
        dragging          = false,
        drag_start_y      = 0,
        drag_start_scroll = 0,
        content_node      = content,
        clip_node         = clip,
        sb_bar            = sb_bar,
        sb_grip           = sb_grip,
        child_ids         = child_ids,
        pad               = pad,
        gap               = gap,
        bottom_pad        = bottom_pad,
        h_resolver        = resolve_h,
    }, { w = w, h = h })
    return { w = w, h = h }
end

return SV