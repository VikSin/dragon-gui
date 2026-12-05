-- ============================================================
--  dragon-gui/dgui_icon.lua
--  "Content" helper: lays out an optional icon (box node playing a
--  flipbook from an atlas) together with a text node inside a parent
--  box.  Used by button, buttongroup, tabview, accordion and header
--  buttons so they all support  icon / icon + text / text only.
--
--  The parent is expected to have a CENTER pivot (all of those do);
--  everything is positioned relative to the parent's centre.
--
--  Options (o):
--    id_prefix   unique id prefix (text node = prefix.."_lbl",
--                icon node = prefix.."_icon")
--    w, h        parent size (needed for align = "left")
--    text        string ("" = icon only)
--    icon        flipbook animation name in theme.icon_atlas (nil = none)
--    icon_pos    "left" (default) | "right" | "top"
--    icon_size   default theme.icon_size
--    icon_color  tint (default white = no tint)
--    text_color, font
--    align       "center" (default) | "left"
--    pad         left padding when align = "left"
--    gap         icon<->text gap (default theme.icon_gap)
--
--  Text goes through dgui_text (rich markup / style / scale options:
--  rich, text_style, text_scale, leading, tracking, text_outline,
--  text_shadow may be passed in o).
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local v3 = H.v3
local mk = H.mk_color
local fb = H.try_flipbook
local TX = require("dragon-gui.dgui_text")

local IC = {}

-- gui.get_layout_objects() documents (x, y) as the object's lower-left
-- corner relative to the text layout's upper-left origin.  The sign of y
-- is not spelled out; flip this if inline sprites appear mirrored
-- vertically in your Defold version.
IC.SPRITE_Y_UP = true

local function new_icon(inst, id, parent, size, color, anim)
    local n = gui.new_box_node(v3(0, 0, 0.2), v3(size, size, 0))
    gui.set_id(n, id)
    gui.set_color(n, mk(color or "#ffffff"))
    gui.set_pivot(n, gui.PIVOT_CENTER)
    gui.set_xanchor(n, gui.ANCHOR_NONE)
    gui.set_yanchor(n, gui.ANCHOR_NONE)
    gui.set_parent(n, parent, false)
    fb(n, anim, inst.theme.icon_atlas)
    return n
end

-- ── Layout (re-run whenever text / icon / parent size changes) ─
function IC.layout(obj)
    local o       = obj.o
    local lbl     = obj.lbl
    local icon    = obj.icon
    local has_i   = icon ~= nil
    local has_t   = o.text ~= ""
    local left    = (o.align == "left")
    local w       = o.w or 0
    local z       = 0.2
    local isz     = o.icon_size
    local gap     = (has_i and has_t) and o.gap or 0

    gui.set_enabled(lbl, has_t)
    if has_i then gui.set_size(icon, v3(isz, isz, 0)) end

    -- text only
    if not has_i then
        if left then
            gui.set_pivot(lbl, gui.PIVOT_W)
            gui.set_position(lbl, v3(-w * 0.5 + o.pad, 0, z))
        else
            gui.set_pivot(lbl, gui.PIVOT_CENTER)
            gui.set_position(lbl, v3(0, 0, z))
        end
        return
    end

    -- icon only
    if not has_t then
        local x = left and (-w * 0.5 + o.pad + isz * 0.5) or 0
        gui.set_position(icon, v3(x, 0, z))
        return
    end

    local tw, th = H.text_size(lbl, TX.visible(obj.inst, o.text, o))
    local sc = TX.scale(obj.inst, o)
    tw, th = tw * sc, th * sc

    -- icon above text
    if o.icon_pos == "top" then
        local total = isz + gap + th
        local top   = total * 0.5
        local cx    = left and (-w * 0.5 + o.pad + math.max(isz, tw) * 0.5) or 0
        gui.set_position(icon, v3(cx, top - isz * 0.5, z))
        gui.set_pivot(lbl, gui.PIVOT_CENTER)
        gui.set_position(lbl, v3(cx, top - isz - gap - th * 0.5, z))
        return
    end

    -- icon left / right of text
    local total = isz + gap + tw
    local cur   = left and (-w * 0.5 + o.pad) or (-total * 0.5)
    gui.set_pivot(lbl, gui.PIVOT_W)
    if o.icon_pos == "right" then
        gui.set_position(lbl, v3(cur, 0, z));              cur = cur + tw + gap
        gui.set_position(icon, v3(cur + isz * 0.5, 0, z))
    else
        gui.set_position(icon, v3(cur + isz * 0.5, 0, z)); cur = cur + isz + gap
        gui.set_position(lbl, v3(cur, 0, z))
    end
end

-- ── Build ─────────────────────────────────────────────────────
function IC.build(inst, parent, o)
    local t = inst.theme
    o.icon_size = o.icon_size or t.icon_size
    o.gap       = o.gap       or t.icon_gap
    o.pad       = o.pad       or 12
    o.text      = o.text      or ""

    local obj = { inst = inst, parent = parent, o = o }

    local lbl = gui.new_text_node(v3(0, 0, 0.2), "")
    gui.set_id(lbl, o.id_prefix .. "_lbl")
    gui.set_color(lbl, mk(o.text_color or t.text))
    gui.set_font(lbl, o.font or t.font)
    gui.set_pivot(lbl, gui.PIVOT_CENTER)
    gui.set_xanchor(lbl, gui.ANCHOR_NONE)
    gui.set_yanchor(lbl, gui.ANCHOR_NONE)
    gui.set_parent(lbl, parent, false)
    obj.lbl = lbl
    TX.style_node(inst, lbl, o)
    TX.set(inst, lbl, o.text, o)

    if o.icon then
        obj.icon = new_icon(inst, o.id_prefix .. "_icon", parent,
            o.icon_size, o.icon_color, o.icon)
    end

    IC.layout(obj)
    return obj
end

-- ── Runtime setters ───────────────────────────────────────────
function IC.set_text(obj, str)
    obj.o.text = str or ""
    TX.set(obj.inst, obj.lbl, obj.o.text, obj.o)
    IC.layout(obj)
end

-- anim = nil removes the icon
function IC.set_icon(obj, anim)
    local o = obj.o
    o.icon = anim
    if not anim then
        if obj.icon then pcall(gui.delete_node, obj.icon); obj.icon = nil end
    elseif obj.icon then
        fb(obj.icon, anim, obj.inst.theme.icon_atlas)
    else
        obj.icon = new_icon(obj.inst, o.id_prefix .. "_icon", obj.parent,
            o.icon_size, o.icon_color, anim)
    end
    IC.layout(obj)
end

-- Rough natural width of a content block (for auto-sizing buttons).
function IC.natural_width(o, char_w, pad_x, inst)
    local len = inst and TX.visible_len(inst, o.text or "", o) or #(o.text or "")
    local tw  = len * (char_w or 10) * (inst and TX.scale(inst, o) or 1)
    if not o.icon then return tw + pad_x * 2 end
    local isz = o.icon_size
    if o.icon_pos == "top" then return math.max(tw, isz) + pad_x * 2 end
    return tw + isz + ((o.text or "") ~= "" and o.gap or 0) + pad_x * 2
end

-- Inline-sprite resolver now lives in dgui_text.lua (alias kept)
IC.resolve_inline_sprites = TX.resolve_inline_sprites
IC.SPRITE_Y_UP = nil   -- moved: use dgui_text.SPRITE_Y_UP

return IC
