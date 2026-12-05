-- ============================================================
--  dragon-gui/dgui_text.lua
--  ONE pipeline for every text node in dragon-gui (labels, buttons, tabs,
--  accordion titles, header, checkbox/radio/slider labels, textarea).
--
--  Defold rich text (native, manual "Rich text markup in Defold"):
--    <color=#RRGGBB> <size=120%|24|+4> <outline size=2 color=#000000>
--    <shadow x=2 y=-2 color=#00000080> <gradient left=# right=#>
--    <ul> <strike> <shake> <wave> <link src=…> <sprite …/>
--  There is NO bold / italic tag — use a different `font` for that.
--  Text nodes parse markup by themselves (there is no enable flag), but
--  only on engines that ship it (1.14.2 alpha at the time of writing).
--
--  Per-widget text options (all optional)
--  ──────────────────────────────────────
--    rich         true  → text may contain markup (default theme.rich_text)
--                 false → text is shown literally ("<" and "&" are escaped)
--    text_style   named preset from theme.text_styles ("title", "muted"…)
--                 or a raw opening-tag string  "<size=130%><color=#fff>"
--                 (closing tags are generated automatically)
--    text_scale   uniform scale of the text node (1 = normal)
--    leading, tracking, text_outline (colour), text_shadow (colour)
--
--  Engines WITHOUT rich text: markup is stripped, so users see clean text
--  instead of literal tags.  Force either way with dgui.set_rich_support().
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local v3 = H.v3
local mk = H.mk_color
local fb = H.try_flipbook

local TX = {}

-- Sign convention for gui.get_layout_objects() y (lower-left corner,
-- local y-up space).  Flip if inline sprites appear mirrored.
TX.SPRITE_Y_UP = true

local OPT_KEYS = { "rich", "text_style", "text_scale", "leading",
                   "tracking", "text_outline", "text_shadow" }

-- ── Engine support ────────────────────────────────────────────
local forced = nil
function TX.set_support(v) forced = v end          -- true | false | nil(auto)
function TX.supported()
    if forced ~= nil then return forced end
    return gui.get_layout_objects ~= nil
end

-- ── String helpers ────────────────────────────────────────────
local ENT = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;",
              ['"'] = "&quot;", ["'"] = "&apos;" }
local DEC = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'" }

-- Make arbitrary text safe to show literally on a markup-capable node.
function TX.escape(s)
    return (tostring(s):gsub("[&<>\"']", ENT))
end

-- Remove markup, decode entities (what the user would see).
function TX.strip(s)
    s = tostring(s):gsub("</?%a[%w_]*[^>]*>", "")
    return (s:gsub("&(%a+);", function(n) return DEC[n] or ("&" .. n .. ";") end))
end

-- Closing tags for a string of opening tags: "<a><b=1>" → "</b></a>"
local function closers(open)
    local names = {}
    for n in open:gmatch("<(%a[%w_]*)") do names[#names + 1] = n end
    local out = {}
    for i = #names, 1, -1 do out[#out + 1] = "</" .. names[i] .. ">" end
    return table.concat(out)
end

-- ── Option resolution ─────────────────────────────────────────
function TX.is_rich(inst, o)
    local r = o and o.rich
    if r == nil then r = inst.theme.rich_text end
    return r == true
end

function TX.scale(inst, o)
    return (o and o.text_scale) or inst.theme.text_scale or 1
end

function TX.style_string(inst, st)
    if not st or st == "" then return nil end
    if st:sub(1, 1) == "<" then return st end
    local presets = inst.theme.text_styles
    local s = presets and presets[st]
    if not s then print("[dgui] unknown text_style '" .. tostring(st) .. "'") end
    return s
end

-- Copy the text options from a schema table (optionally key-prefixed,
-- e.g. prefix "tab_" reads tab_rich, tab_text_style, …).  Later calls
-- override earlier ones for keys that are present.
function TX.copy_opts(dst, src, prefix)
    prefix = prefix or ""
    for _, k in ipairs(OPT_KEYS) do
        local v = src[prefix .. k]
        if v ~= nil then dst[k] = v end
    end
    return dst
end

-- What the user will actually SEE (for sizing estimates).
function TX.visible(inst, str, o)
    str = tostring(str or "")
    if TX.is_rich(inst, o) then return TX.strip(str) end
    return str
end
function TX.visible_len(inst, str, o)
    return #TX.visible(inst, str, o)
end

-- Raw text → string actually handed to gui.set_text.
function TX.resolve(inst, str, o)
    str = tostring(str or "")
    local rich = TX.is_rich(inst, o)
    if not TX.supported() then
        return rich and TX.strip(str) or str      -- clean text on old engines
    end
    local s = rich and str or TX.escape(str)
    local open = TX.style_string(inst, o and o.text_style)
    if open then s = open .. s .. closers(open) end
    return s
end

-- ── Node-level style (scale / leading / tracking / outline / shadow) ─
function TX.style_node(inst, node, o)
    local sc = TX.scale(inst, o)
    if sc ~= 1 then gui.set_scale(node, vmath.vector3(sc, sc, 1)) end
    if o then
        if o.leading       then gui.set_leading(node, o.leading) end
        if o.tracking      then gui.set_tracking(node, o.tracking) end
        if o.text_outline  then gui.set_outline(node, mk(o.text_outline)) end
        if o.text_shadow   then gui.set_shadow(node, mk(o.text_shadow)) end
    end
end

-- ════════════════════════════════════════════════════════════════
--  Inline sprites
--  <sprite animation=coin width=1em/> only RESERVES space; this parks a
--  real box node + flipbook in each reserved slot, read from
--  gui.get_layout_objects().  Per the API reference those coordinates
--  are the object's lower-left corner relative to the node's pivot
--  (before scale/rotation), which is also the space the node's children
--  live in — so this works for ANY text node pivot.
--    sprite attrs: animation=<flipbook> (falls back to src=),
--                  atlas=<atlas> (falls back to theme.icon_atlas)
-- ════════════════════════════════════════════════════════════════
function TX.resolve_inline_sprites(inst, text_node, holder)
    if not gui.get_layout_objects then return 0 end
    local ok, objs = pcall(gui.get_layout_objects, text_node)
    if not ok or not objs then return 0 end

    local used = 0
    for _, ob in ipairs(objs) do
        if ob.type == "sprite" then
            used = used + 1
            local n = holder[used]
            if not n then
                n = gui.new_box_node(v3(0, 0, 0.2), v3(ob.width, ob.height, 0))
                gui.set_pivot(n, gui.PIVOT_CENTER)
                gui.set_xanchor(n, gui.ANCHOR_NONE)
                gui.set_yanchor(n, gui.ANCHOR_NONE)
                gui.set_parent(n, text_node, false)
                gui.set_color(n, mk("#ffffff"))
                holder[used] = n
            end
            gui.set_enabled(n, true)
            gui.set_size(n, v3(ob.width, ob.height, 0))
            local cy = TX.SPRITE_Y_UP and (ob.y + ob.height * 0.5)
                                       or (-ob.y + ob.height * 0.5)
            gui.set_position(n, v3(ob.x + ob.width * 0.5, cy, 0.2))
            local a = ob.attributes or {}
            fb(n, a.animation or a.src, a.atlas or inst.theme.icon_atlas)
        end
    end
    for i = used + 1, #holder do gui.set_enabled(holder[i], false) end
    return used
end

-- Set a text node's text through the pipeline.  `o` is the node's option
-- bag (also used to remember its sprite holder between calls).
function TX.set(inst, node, raw, o)
    raw = tostring(raw or "")
    gui.set_text(node, TX.resolve(inst, raw, o))
    if o and TX.supported() and TX.is_rich(inst, o) and raw:find("<sprite", 1, true) then
        o.sprite_holder = o.sprite_holder or {}
        TX.resolve_inline_sprites(inst, node, o.sprite_holder)
    elseif o and o.sprite_holder then
        for _, n in ipairs(o.sprite_holder) do gui.set_enabled(n, false) end
    end
end

return TX
