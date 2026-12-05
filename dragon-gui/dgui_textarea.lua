-- ============================================================
--  dragon-gui/dgui_textarea.lua
--
--  Multi-line text area with:
--    * its own word-wrapping  → every visual line is known exactly
--    * EVERY visual line is its own text node, placed with the same
--      formula as the caret and the selection boxes
--          y(line i) = top - (i-1) * line_h
--      so text, caret and selection can never drift apart, whatever the
--      engine thinks its line spacing is
--    * line_h is read from the engine's real text layout
--      (gui.get_layout_objects) when available, else from font metrics,
--      else from the schema (line_height = …)
--    * tap / click → caret via a gui.pick_node probe (no dependence on
--      gui.screen_to_local conventions, any parent scale / position)
--    * real caret (blinking box), drag to select (desktop) · drag to
--      scroll (touch devices), double tap = word, triple = line,
--      4th = all, Left/Right/Up/Down/Home/End/Delete (+Shift)
--    * clipboard-ready API: get_selection / insert / cut / copy / paste /
--      delete_line … and a pluggable clipboard provider
--    * scrollbar, mouse wheel, placeholder, max_length, rich-text
--      read-only mode (engine wrap, no caret)
--
--  Schema
--  ──────
--  {
--    type = "textarea", id = "notes",
--    x, y, w, h,                  -- h default theme.textarea_h
--    text = "", placeholder = "Type here…",
--    editable   = false,          -- true → tap to focus, type, edit
--    selectable = nil,            -- allow selecting/copying (default = editable)
--    multiline  = true,           -- false → single line, Enter ignored
--    max_length = nil,            -- codepoints (editable)
--    line_height = nil,           -- override the line step (unscaled GUI units)
--    auto_scroll = false,         -- stick to bottom on append_text (log view)
--    drag_select = nil,           -- true: drag selects · false: drag scrolls
--                                 --   (default: true desktop, false mobile)
--    keep_focus_ids = {"copy_btn","paste_btn"},
--    rich = nil,                  -- markup (read-only only); engine wrap, no caret
--    text_scale, leading, tracking, padding, border_width, show_scrollbar,
--    font, text_color, background_color, border_color, focus_border_color,
--    selection_color, caret_color, caret_width, background_texture,
--    on_change = function(id, text) end,
--    on_focus  = function(id) end,
--    on_blur   = function(id) end,
--    on_select = function(id, from, to, text) end,
--    on_cursor = function(id, index, line, col) end,
--  }
--
--  Cursor indices are CODEPOINT positions: 0 = before the first
--  character, #text = after the last one.
--
--  game.input_binding entries
--  ──────────────────────────
--    Text trigger → text · KEY_BACKSPACE → key_backspace · KEY_ENTER → key_enter
--    KEY_ESC → key_esc · KEY_DELETE → key_delete · KEY_LEFT/RIGHT/UP/DOWN →
--    key_left/right/up/down · KEY_HOME/END → key_home/key_end ·
--    KEY_LSHIFT + KEY_RSHIFT → key_shift (optional)
--
--  Debugging
--  ─────────
--    require("dragon-gui.dgui_textarea").DEBUG = true
--  prints the line height + where it came from, and each tap:
--  "tap clip(x,y) → line N pos P".
-- ============================================================

local H   = require("dragon-gui.dgui_helpers")
local TX  = require("dragon-gui.dgui_text")
local v3  = H.v3
local v4  = H.v4
local mk  = H.mk_color
local fb  = H.try_flipbook
local vis = H.is_node_visible

local TA = {}

TA.DEBUG = false

local TEXT       = hash("text")
local MARKED     = hash("marked_text")
local KEY_BACK   = hash("key_backspace")
local KEY_ENTER  = hash("key_enter")
local KEY_ESC    = hash("key_esc")
local KEY_DEL    = hash("key_delete")
local KEY_LEFT   = hash("key_left")
local KEY_RIGHT  = hash("key_right")
local KEY_UP     = hash("key_up")
local KEY_DOWN   = hash("key_down")
local KEY_HOME   = hash("key_home")
local KEY_END    = hash("key_end")
local KEY_SHIFT  = hash("key_shift")

local DRAG_THRESHOLD = 8      -- virtual px before a touch becomes a drag
local MULTI_TAP_TIME = 0.45   -- seconds between taps of a double/triple tap
local MULTI_TAP_DIST = 24     -- local px the taps may wander

local shift_down  = false
local enter_bound = false

local LITERAL = { rich = false }   -- lines are literal text (never markup)

-- ── Small utils ───────────────────────────────────────────────
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local function clamp(v, lo, hi) return max(lo, min(hi, v)) end

local function dbg(...) if TA.DEBUG then print("[dgui.textarea]", ...) end end

local function now()
    local ok, t = pcall(function() return socket.gettime() end)
    if ok and t then return t end
    return os.clock()
end

local mobile_cache
local function is_mobile()
    if mobile_cache == nil then
        mobile_cache = false
        local ok, info = pcall(sys.get_sys_info)
        if ok and info then
            local n = info.system_name
            mobile_cache = (n == "Android" or n == "iPhone OS")
        end
    end
    return mobile_cache
end

-- ── UTF-8 ─────────────────────────────────────────────────────
local function u8_chars(s)
    local t, n = {}, 0
    for ch in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1; t[n] = ch
    end
    return t
end

-- ── Clipboard provider ───────────────────────────────────────
local clip_provider = nil
local internal_clip = ""

function TA.set_clipboard(provider) clip_provider = provider end

local function clip_set(s)
    internal_clip = s or ""
    if clip_provider then
        local f = clip_provider.set or clip_provider.copy
        if f then pcall(f, internal_clip) end
    end
end

local function clip_get()
    if clip_provider then
        local f = clip_provider.get or clip_provider.paste
        if f then
            local ok, v = pcall(f)
            if ok and type(v) == "string" then return v end
        end
    end
    return internal_clip
end

-- ════════════════════════════════════════════════════════════════
--  TEXT MEASUREMENT
--  Current engines: resource.get_text_metrics(font_resource, text, opts)
--  (the GUI-level gui.get_text_metrics* functions no longer exist).
-- ════════════════════════════════════════════════════════════════
local warned = {}
local function warn_once(key, msg)
    if warned[key] then return end
    warned[key] = true
    print("[dgui] textarea: " .. msg)
end

local function font_resource_of(node)
    local ok, r = pcall(function() return gui.get_font_resource(gui.get_font(node)) end)
    if ok then return r end
    return nil
end

-- wrap=true → line breaks honoured ("\n" counts); false → single measurement
local function metrics(st, str, wrap)
    if st.font_res and resource and resource.get_text_metrics then
        local ok, m = pcall(resource.get_text_metrics, st.font_res, str, {
            width      = wrap and 100000 or 0,
            line_break = wrap and true or false,
            leading    = st.leading,
            tracking   = st.tracking,
        })
        if ok and m then return m end
        warn_once("res", "resource.get_text_metrics failed: " .. tostring(m))
    end
    if gui.get_text_metrics then            -- older engines
        local ok, m = pcall(gui.get_text_metrics, st.font, str,
            wrap and 100000 or 0, wrap and true or false, st.leading, st.tracking)
        if ok and m then return m end
    end
    warn_once("estimate", "no usable text metrics — positions are ESTIMATES")
    return { width = #str * 10, height = 20 }
end

-- Width of a string in UNSCALED font units.  Measured as
-- width(str.."|") - width("|") so trailing spaces are counted.
local function mw(st, str)
    if str == "" then return 0 end
    local c = st.wc[str]
    if c then return c end
    local w = metrics(st, str .. "|", false).width - st.bar_w
    if w < 0 then w = 0 end
    if st.wc_n > 6000 then st.wc, st.wc_n = {}, 0 end
    st.wc[str] = w
    st.wc_n = st.wc_n + 1
    return w
end

local function sub(st, a, b)
    if b < a then return "" end
    return table.concat(st.chars, "", a, b)
end

-- ── Line height ──────────────────────────────────────────────
-- 1) the engine's REAL layout: two <link> objects on two lines of an
--    invisible text node; their y difference is the line step it draws with
-- 2) font metrics of "A\nA" minus "A" (line_break on)
-- 3) single-line height
local function layout_step(st)
    if not (TX.supported() and gui.get_layout_objects and st.cal_node) then return nil end
    local n = st.cal_node
    gui.set_text(n, "<link id=dgui_a>A</link>\n<link id=dgui_b>A</link>")
    local ok, objs = pcall(gui.get_layout_objects, n)
    gui.set_text(n, "")
    if not ok or type(objs) ~= "table" then return nil end
    local ha, hb = hash("dgui_a"), hash("dgui_b")
    local ya, yb
    for _, o in ipairs(objs) do
        if o.id == ha then ya = o.y elseif o.id == hb then yb = o.y end
    end
    if ya and yb and ya ~= yb then return abs(ya - yb) end
    return nil
end

local function calibrate_line_h(st)
    if st.line_override then return st.line_override, "override" end
    local step = layout_step(st)
    if step and step > 0 then return step, "layout" end
    local m1 = metrics(st, "A", true)
    local m2 = metrics(st, "A\nA", true)
    local lh = (m2.height or 0) - (m1.height or 0)
    if lh > 0 then return lh, "metrics-step" end
    if (m1.height or 0) > 0 then return m1.height, "metrics-height" end
    return 20, "default"
end

-- ════════════════════════════════════════════════════════════════
--  WRAPPING / LINES
--  line = { a = first char index, b = last char index (b = a-1 when
--           empty), hard = last visual line of its paragraph,
--           nl = a "\n" character follows (at index b+1) }
-- ════════════════════════════════════════════════════════════════
local function wrap_lines(st)
    local chars, n = st.chars, #st.chars
    local wrap_w = st.wrap_w
    local lines = {}

    local function width(a, b) return mw(st, sub(st, a, b)) end

    local i = 1
    while true do
        local j = i
        while j <= n and chars[j] ~= "\n" do j = j + 1 end
        local a, b = i, j - 1
        local has_nl = (j <= n)

        if b < a then
            lines[#lines + 1] = { a = a, b = b, hard = true, nl = has_nl }
        else
            local ls = a
            while ls <= b do
                local fit_end = ls - 1
                local k = ls
                while k <= b do
                    local te = k
                    while te <= b and chars[te] ~= " " do te = te + 1 end
                    local se = te
                    while se <= b and chars[se] == " " do se = se + 1 end
                    local vis_w = (te - 1 >= ls) and width(ls, te - 1) or 0
                    if vis_w <= wrap_w then
                        fit_end = se - 1
                        k = se
                    else
                        break
                    end
                end
                if fit_end < ls then
                    local e = ls
                    while e < b and width(ls, e + 1) <= wrap_w do e = e + 1 end
                    fit_end = e
                end
                lines[#lines + 1] = { a = ls, b = fit_end, hard = false, nl = false }
                ls = fit_end + 1
            end
            lines[#lines].hard = true
            lines[#lines].nl   = has_nl
        end

        if not has_nl then break end
        i = j + 1
    end
    return lines
end

-- Which visual line shows caret position p (0..#chars)?
local function line_of(st, p)
    local lines = st.lines
    for i = 1, #lines do
        local L = lines[i]
        if p < L.b + (L.hard and 1 or 0)
        or (st.aff and not L.hard and p == L.b) then
            return i
        end
    end
    return #lines
end

local function x_in_line(st, L, p)
    if p < L.a then return 0 end
    return mw(st, sub(st, L.a, p))
end

local function caret_line_x(st)
    local li = line_of(st, st.cur)
    return li, x_in_line(st, st.lines[li], st.cur)
end

-- Nearest caret position in line L for unscaled x.
local function hit_in_line(st, L, x)
    if L.b < L.a then return L.a - 1, nil, false end
    local lo, hi = L.a - 1, L.b
    if x <= 0 then return lo, L.a, false end
    local function w(p) return (p < L.a) and 0 or mw(st, sub(st, L.a, p)) end
    if x >= w(hi) then return L.b, L.b, (not L.hard) end
    while hi - lo > 1 do
        local mid = floor((lo + hi) / 2)
        if w(mid) <= x then lo = mid else hi = mid end
    end
    local p = (x - w(lo) < w(hi) - x) and lo or hi
    return p, hi, (not L.hard) and (p == L.b)
end

-- ════════════════════════════════════════════════════════════════
--  SELECTION helpers
-- ════════════════════════════════════════════════════════════════
local function sel_bounds(st)
    if st.anchor and st.anchor ~= st.cur then
        return min(st.anchor, st.cur), max(st.anchor, st.cur)
    end
    return nil
end

local function cls(c)
    if c == " " or c == "\t" then return 1
    elseif c == "\n" then return 2
    elseif c:match("^[%w_]$") or c:byte() >= 128 then return 3
    end
    return 4
end

local function word_range(st, idx)
    local chars, n = st.chars, #st.chars
    if not idx or idx < 1 or idx > n then return nil end
    local c = cls(chars[idx])
    local s, e = idx, idx
    while s > 1 and cls(chars[s - 1]) == c do s = s - 1 end
    while e < n and cls(chars[e + 1]) == c do e = e + 1 end
    return s - 1, e
end

local function logical_line_of(st, p)
    local k = 1
    for i = 1, min(p, #st.chars) do
        if st.chars[i] == "\n" then k = k + 1 end
    end
    return k
end

local function logical_bounds(st, k)
    local chars, n = st.chars, #st.chars
    local line, s = 1, 0
    for i = 1, n do
        if chars[i] == "\n" then
            if line == k then return s, i - 1, true end
            line = line + 1
            s = i
        end
    end
    if line == k then return s, n, false end
    return nil
end

local function line_range(st, k)
    local s, e, nl = logical_bounds(st, k)
    if not s then return nil end
    local lo, hi = s, e + (nl and 1 or 0)
    if not nl and s >= 1 then lo = s - 1 end
    return lo, hi
end

-- ════════════════════════════════════════════════════════════════
--  EDIT primitives
-- ════════════════════════════════════════════════════════════════
local function remove_range(st, a, b)
    local chars, n = st.chars, #st.chars
    local cnt = b - a + 1
    if cnt <= 0 then return end
    for i = a, n - cnt do chars[i] = chars[i + cnt] end
    for i = n - cnt + 1, n do chars[i] = nil end
end

local function insert_chars(st, pos, new)
    local chars, n, m = st.chars, #st.chars, #new
    for i = n, pos + 1, -1 do chars[i + m] = chars[i] end
    for i = 1, m do chars[pos + i] = new[i] end
end

local function delete_selection_raw(st)
    local lo, hi = sel_bounds(st)
    if not lo then return false end
    remove_range(st, lo + 1, hi)
    st.cur, st.anchor, st.aff = lo, nil, false
    return true
end

local function insert_text_raw(st, str, max_len, multiline)
    str = tostring(str or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    if not multiline then str = str:gsub("\n", " ") end
    local new = u8_chars(str)
    delete_selection_raw(st)
    if max_len then
        local room = max_len - #st.chars
        if room <= 0 then return end
        while #new > room do new[#new] = nil end
    end
    if #new == 0 then return end
    insert_chars(st, st.cur, new)
    st.cur = st.cur + #new
    st.aff = false
end

-- ════════════════════════════════════════════════════════════════
--  RENDER: line nodes, selection boxes, caret, scroll
-- ════════════════════════════════════════════════════════════════
local function top_y(st)         -- clip-space y of the text block's top edge
    return -st.pad - st.voff + st.scroll_y
end

-- Visible visual lines [i0, i1] and the shared geometry
local function visible_range(st)
    local lhs = st.line_h * st.scale
    local ty  = top_y(st)
    local i0  = max(1, floor(ty / lhs) + 1)
    local i1  = min(#st.lines, ceil((ty + st.clip_h) / lhs))
    return i0, i1, lhs, ty
end

local function reset_blink(st)
    if not st.caret then return end
    gui.cancel_animations(st.caret, "color.w")
    gui.set_color(st.caret, st.caret_col)
    if st.focused then
        gui.animate(st.caret, "color.w", 0, gui.EASING_INOUTSINE,
            0.6, 0.35, nil, gui.PLAYBACK_LOOP_PINGPONG)
    end
end

-- Line text nodes (pool, only the visible lines get a node)
local function ensure_line_pool(st, n)
    local pool = st.line_pool
    for i = #pool + 1, n do
        local node = gui.new_text_node(v3(0, 0, 0.1), "")
        gui.set_id(node, st.id .. "_ln" .. i)
        gui.set_color(node, mk(st.text_color))
        gui.set_font(node, st.font)
        gui.set_pivot(node, gui.PIVOT_NW)
        gui.set_xanchor(node, gui.ANCHOR_NONE)
        gui.set_yanchor(node, gui.ANCHOR_NONE)
        gui.set_parent(node, st.clip, false)
        gui.set_line_break(node, false)
        TX.style_node(st.inst, node, st.topts)
        gui.set_enabled(node, false)
        if st.caret then gui.move_below(node, st.caret) end   -- keep text under caret/scrollbar
        pool[i] = node
    end
end

local function render_lines(st)
    local i0, i1, lhs, ty = visible_range(st)
    ensure_line_pool(st, max(0, i1 - i0 + 1))
    local ox   = st.pad - st.scroll_x
    local used = 0
    for i = i0, i1 do
        used = used + 1
        local n = st.line_pool[used]
        local L = st.lines[i]
        local s = sub(st, L.a, L.b)
        if st.line_txt[used] ~= s then
            gui.set_text(n, TX.resolve(st.inst, s, LITERAL))
            st.line_txt[used] = s
        end
        gui.set_position(n, v3(ox, ty - (i - 1) * lhs, 0.1))
        gui.set_enabled(n, true)
    end
    for k = used + 1, #st.line_pool do
        gui.set_enabled(st.line_pool[k], false)
        st.line_txt[k] = nil
    end
end

local function render_overlay(st)
    local sc  = st.scale
    local i0, i1, lhs, oy = visible_range(st)
    local ox  = st.pad - st.scroll_x
    local lines = st.lines
    local lo, hi = sel_bounds(st)

    local used = 0
    if lo then
        local nlw = mw(st, " ")
        for i = i0, i1 do
            local L = lines[i]
            local x0, x1
            local sa, sb = max(lo + 1, L.a), min(hi, L.b)
            if sa <= sb then
                x0 = (sa > L.a) and mw(st, sub(st, L.a, sa - 1)) or 0
                x1 = mw(st, sub(st, L.a, sb))
            end
            if L.nl and lo <= L.b and hi >= L.b + 1 then
                if not x0 then
                    x0 = mw(st, sub(st, L.a, L.b)); x1 = x0
                end
                x1 = x1 + nlw
            end
            if x0 then
                used = used + 1
                local n = st.sel_pool[used]
                if not n then break end
                gui.set_enabled(n, true)
                gui.set_position(n, v3(ox + x0 * sc, oy - (i - 1) * lhs, 0.05))
                gui.set_size(n, v3(max(1, (x1 - x0) * sc), lhs, 0))
            end
        end
    end
    for i = used + 1, #st.sel_pool do gui.set_enabled(st.sel_pool[i], false) end

    local show = st.focused and st.editable and not lo
    gui.set_enabled(st.caret, show and true or false)
    if show then
        local li, x = caret_line_x(st)
        gui.set_position(st.caret, v3(ox + x * sc, oy - (li - 1) * lhs, 0.3))
        gui.set_size(st.caret, v3(st.caret_w, lhs, 0))
    end
end

local function apply_scroll(st)
    if st.custom then
        render_lines(st)
        gui.set_position(st.ph_node, v3(st.pad, -st.pad - st.voff, 0.1))
    else
        gui.set_position(st.text_node, v3(st.pad, -st.pad + st.scroll_y, 0.1))
    end
    if st.sb_grip then
        local on = st.max_scroll > 0
        gui.set_enabled(st.sb_bar, on)
        gui.set_enabled(st.sb_grip, on)
        if on then
            local pct    = st.scroll_y / st.max_scroll
            local grip_h = max(24, (st.clip_h / max(st.content_h, 1)) * st.clip_h)
            gui.set_size(st.sb_grip, v3(st.sb_w, grip_h, 0))
            gui.set_position(st.sb_grip,
                v3(st.clip_w - st.sb_w, -((st.clip_h - grip_h) * pct), 1))
        end
    end
    if st.custom then render_overlay(st) end
end

-- Re-wrap + scroll range (custom mode).
local function relayout(st)
    st.text  = table.concat(st.chars)
    st.lines = wrap_lines(st)
    gui.set_enabled(st.ph_node, #st.chars == 0)

    local lhs = st.line_h * st.scale
    if st.multiline then
        st.voff = 0
        st.content_h  = #st.lines * lhs + st.pad * 2
        st.max_scroll = max(0, st.content_h - st.clip_h)
        st.scroll_y   = clamp(st.scroll_y, 0, st.max_scroll)
        st.scroll_x   = 0
    else
        st.voff = max(0, (st.clip_h - lhs) * 0.5 - st.pad)
        st.content_h, st.max_scroll, st.scroll_y = lhs + st.pad * 2, 0, 0
        local tw   = mw(st, st.text) * st.scale
        local view = st.clip_w - st.pad * 2
        st.scroll_x = (tw <= view) and 0 or clamp(st.scroll_x, 0, tw - view + st.caret_w)
    end
end

local function ensure_caret_visible(st)
    if not st.custom then return end
    local lhs = st.line_h * st.scale
    local li, x = caret_line_x(st)
    if st.multiline then
        local top = (li - 1) * lhs
        local bot = top + lhs + st.pad * 2
        if top < st.scroll_y then
            st.scroll_y = top
        elseif bot > st.scroll_y + st.clip_h then
            st.scroll_y = bot - st.clip_h
        end
        st.scroll_y = clamp(st.scroll_y, 0, st.max_scroll)
    else
        local xp   = x * st.scale
        local view = st.clip_w - st.pad * 2
        if xp - st.scroll_x > view then
            st.scroll_x = xp - view + st.caret_w
        elseif xp < st.scroll_x then
            st.scroll_x = xp
        end
        st.scroll_x = max(0, st.scroll_x)
    end
end

-- Re-read the line step from the engine; re-layout if it changed.
local function recalibrate(st, force)
    if not st.custom then return end
    if not force and (st.line_src == "layout" or st.line_src == "override") then return end
    local h, src = calibrate_line_h(st)
    st.line_src = src
    if abs(h - st.line_h) > 0.01 then
        dbg(("line height %.2f → %.2f (%s)"):format(st.line_h, h, src))
        st.line_h = h
        relayout(st)
        apply_scroll(st)
    end
end

-- Engine-wrapped refresh used for rich read-only areas
local function refresh_rich(inst, entry, stick_bottom)
    local st = entry.state
    TX.set(inst, st.text_node, st.text, st.topts)
    gui.set_enabled(st.ph_node, st.text == "")

    local _, th = H.text_size(st.text_node, TX.visible(inst, st.text, st.topts), 10)
    st.content_h  = th * st.scale + st.pad * 2
    st.max_scroll = max(0, st.content_h - st.clip_h)
    if stick_bottom then
        st.scroll_y = st.max_scroll
    else
        st.scroll_y = clamp(st.scroll_y, 0, st.max_scroll)
    end
    apply_scroll(st)
    if st.rich and TX.supported() then
        TX.resolve_inline_sprites(inst, st.text_node, st.sprite_holder)
    end
end

local function refresh(inst, entry, stick_bottom)
    local st = entry.state
    if st.custom then
        relayout(st)
        if stick_bottom then st.scroll_y = st.max_scroll end
        apply_scroll(st)
    else
        refresh_rich(inst, entry, stick_bottom)
    end
end

-- ════════════════════════════════════════════════════════════════
--  CALLBACKS
-- ════════════════════════════════════════════════════════════════
local function fire_change(inst, id, entry)
    local st = entry.state
    if entry.schema.on_change then entry.schema.on_change(id, st.text) end
    if inst._global_on_change then inst._global_on_change(id, "textarea", st.text) end
end

local function cursor_info(st)
    local line, col = 1, 1
    for i = 1, st.cur do
        if st.chars[i] == "\n" then line = line + 1; col = 1 else col = col + 1 end
    end
    return line, col
end

local function notify(inst, id, entry)
    local st = entry.state
    if not st.custom then return end
    local lo, hi = sel_bounds(st)
    local key = st.cur .. ":" .. tostring(lo) .. ":" .. tostring(hi)
    if key == st.last_key then return end
    local old_cur = st.last_cur
    st.last_key, st.last_cur = key, st.cur
    local s = entry.schema
    if s.on_cursor and old_cur ~= st.cur then
        local line, col = cursor_info(st)
        s.on_cursor(id, st.cur, line, col)
    end
    if s.on_select then
        if lo then s.on_select(id, lo, hi, sub(st, lo + 1, hi))
        else s.on_select(id, nil, nil, "") end
    end
end

local function commit(inst, id, entry, text_changed)
    local st = entry.state
    if text_changed then relayout(st) end
    ensure_caret_visible(st)
    apply_scroll(st)
    reset_blink(st)
    if text_changed then fire_change(inst, id, entry) end
    notify(inst, id, entry)
end

local function move_to(st, p, aff, extend, keep_goal)
    if extend then
        if not st.anchor then st.anchor = st.cur end
    else
        st.anchor = nil
    end
    st.cur = clamp(p, 0, #st.chars)
    st.aff = aff or false
    if st.anchor == st.cur then st.anchor = nil end
    if not keep_goal then st.goal_x = nil end
end

-- ════════════════════════════════════════════════════════════════
--  BUILD
-- ════════════════════════════════════════════════════════════════
local function new_node_base(node, id, parent)
    gui.set_id(node, id)
    gui.set_pivot(node, gui.PIVOT_NW)
    gui.set_xanchor(node, gui.ANCHOR_NONE)
    gui.set_yanchor(node, gui.ANCHOR_NONE)
    gui.set_parent(node, parent, false)
end

function TA.build(inst, s, parent_node)
    local t   = inst.theme
    local id  = s.id or inst:_next_id("ta")
    local w   = s.w or 300
    local h   = s.h or t.textarea_h
    local x   = s._abs_x or s.x or 0
    local y   = s._abs_y or s.y or 0
    local bw  = s.border_width or t.textarea_border_w
    local pad = s.padding or t.textarea_pad
    local editable   = (s.editable == true)
    local multiline  = (s.multiline ~= false)
    local selectable = s.selectable
    if selectable == nil then selectable = editable end

    local want_rich = s.rich
    if want_rich == nil then want_rich = t.rich_text end
    local rich   = (want_rich == true) and not editable
    local custom = not rich
    local topts  = TX.copy_opts({}, s)
    topts.rich   = rich
    local sc     = TX.scale(inst, topts)
    local show_bar = (s.show_scrollbar ~= false) and multiline
    local sb_w   = t.scrollbar_w

    local clip_w, clip_h = w - bw * 2, h - bw * 2
    local wrap_w
    if custom and not multiline then
        wrap_w = math.huge
    else
        wrap_w = (clip_w - pad * 2 - (show_bar and (sb_w + 2) or 0)) / sc
    end

    local st = {
        inst = inst, id = id,
        text = "", chars = {}, lines = { { a = 1, b = 0, hard = true, nl = false } },
        cur = 0, anchor = nil, aff = false, goal_x = nil,
        editable = editable, selectable = selectable, multiline = multiline,
        custom = custom, rich = rich,
        focused = false, gesture = nil,
        font = s.font or t.font,
        text_color = s.text_color or t.textarea_text,
        leading = s.leading or 1, tracking = s.tracking or 0,
        wc = {}, wc_n = 0,
        wrap_w = wrap_w, pad = pad, scale = sc,
        clip_w = clip_w, clip_h = clip_h, voff = 0,
        content_h = 0, max_scroll = 0, scroll_x = 0, scroll_y = 0,
        sb_w = sb_w, sprite_holder = {}, topts = topts,
        tap_n = 0, tap_t = 0, tap_x = 0, tap_y = 0,
        caret_w = (s.caret_width or 2),
        line_pool = {}, line_txt = {}, sel_pool = {},
        line_override = s.line_height,
    }
    if s.drag_select ~= nil then st.drag_select = s.drag_select
    else st.drag_select = not is_mobile() end

    local frame = inst:_box(id .. "_frame", v3(x, -y, 0), v3(w, h, 0),
        s.border_color or t.textarea_border, parent_node)

    local clip = gui.new_box_node(v3(bw, -bw, 0.1), v3(clip_w, clip_h, 0))
    gui.set_color(clip, mk(s.background_color or t.textarea_bg))
    new_node_base(clip, id .. "_clip", frame)
    fb(clip, s.background_texture)
    gui.set_clipping_mode(clip, gui.CLIPPING_MODE_STENCIL)
    gui.set_clipping_visible(clip, true)
    gui.set_clipping_inverted(clip, false)
    st.frame, st.clip = frame, clip

    local function make_text(suffix, str, col, wrap)
        local n = gui.new_text_node(v3(pad, -pad, 0.1), str)
        gui.set_color(n, mk(col))
        gui.set_font(n, st.font)
        new_node_base(n, id .. suffix, clip)
        if wrap then
            gui.set_line_break(n, true)
            gui.set_size(n, v3(wrap_w, 20, 0))
        else
            gui.set_line_break(n, false)
        end
        TX.style_node(inst, n, topts)
        return n
    end

    if custom then
        -- invisible node used only to read the engine's layout / font
        local cal = gui.new_text_node(v3(0, 0, 0), "")
        gui.set_color(cal, v4(0, 0, 0, 0))
        gui.set_font(cal, st.font)
        new_node_base(cal, id .. "_cal", clip)
        gui.set_line_break(cal, false)
        pcall(function()
            gui.set_leading(cal, st.leading)
            gui.set_tracking(cal, st.tracking)
        end)
        st.cal_node = cal
        st.font_res = font_resource_of(cal)

        st.chars = u8_chars((tostring(s.text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")))
        if not multiline then
            for i = 1, #st.chars do if st.chars[i] == "\n" then st.chars[i] = " " end end
        end
        st.cur   = #st.chars
        st.bar_w = metrics(st, "|", false).width

        st.line_h, st.line_src = calibrate_line_h(st)
        if st.line_h <= 0 then st.line_h = 20 end
        dbg(("'%s' line height %.2f via %s, '|' width %.2f"):format(
            id, st.line_h, st.line_src, st.bar_w))
        if st.line_src == "metrics-height" or st.line_src == "default" then
            warn_once("lh" .. id, ("'%s': line height %.1f comes from font metrics only; "
                .. "if lines look cramped or loose set line_height = … on this textarea"):format(
                    id, st.line_h))
        end

        -- selection boxes (below the text)
        local sel_col = mk(s.selection_color or t.textarea_selection or "#FF8A5C66")
        local visible_n = ceil(clip_h / (st.line_h * sc))
        local count = multiline and max(6, visible_n + 3) or 2
        for i = 1, count do
            local n = gui.new_box_node(v3(0, 0, 0.05), v3(10, 10, 0))
            gui.set_color(n, sel_col)
            new_node_base(n, id .. "_sel" .. i, clip)
            gui.set_enabled(n, false)
            st.sel_pool[i] = n
        end
        -- line text nodes
        ensure_line_pool(st, multiline and (visible_n + 2) or 2)
    else
        st.text = s.text or ""
    end

    local ph_node = make_text("_placeholder", "", t.textarea_placeholder,
        (wrap_w ~= math.huge))
    st.ph_node = ph_node
    if not custom then
        st.text_node = make_text("_text", s.text or "", st.text_color, true)
    end

    if custom then
        st.caret_col = mk(s.caret_color or t.textarea_caret or st.text_color)
        local c = gui.new_box_node(v3(0, 0, 0.3), v3(st.caret_w, st.line_h * sc, 0))
        gui.set_color(c, st.caret_col)
        new_node_base(c, id .. "_caret", clip)
        gui.set_enabled(c, false)
        st.caret = c

        -- invisible hit-test probe (tap → text position through gui.pick_node)
        local probe = gui.new_box_node(v3(0, 0, 0), v3(1, 1, 0))
        gui.set_color(probe, v4(0, 0, 0, 0))
        new_node_base(probe, id .. "_probe", clip)
        gui.set_enabled(probe, false)
        st.hit_probe = probe
    end

    if show_bar then
        local sb_bar = gui.new_box_node(v3(clip_w - sb_w, 0, 0.5), v3(sb_w, clip_h, 0))
        gui.set_color(sb_bar, mk(t.scrollbar_bg))
        new_node_base(sb_bar, id .. "_sb_bar", clip)

        local sb_grip = gui.new_box_node(v3(clip_w - sb_w, 0, 1), v3(sb_w, 24, 0))
        gui.set_color(sb_grip, mk(t.scrollbar_fg))
        new_node_base(sb_grip, id .. "_sb_grip", clip)
        st.sb_bar, st.sb_grip = sb_bar, sb_grip
    end

    inst:_store(id, "textarea", frame, s, st, { w = w, h = h })
    TX.set(inst, ph_node, s.placeholder or "", topts)

    refresh(inst, inst._nodes[id], false)
    return { w = w, h = h }
end

-- ════════════════════════════════════════════════════════════════
--  FOCUS / BLUR
-- ════════════════════════════════════════════════════════════════
function TA.focus(inst, id)
    local entry = inst._nodes[id]
    if not entry or not entry.state.editable then return end
    if inst._focus_ta == id then return end
    if inst._focus_ta then TA.blur(inst) end
    local st = entry.state
    inst._focus_ta = id
    st.focused = true
    recalibrate(st)       -- the engine layout may not have been ready at build time
    gui.set_color(st.frame, mk(entry.schema.focus_border_color or inst.theme.textarea_border_focus))
    pcall(gui.show_keyboard, gui.KEYBOARD_TYPE_DEFAULT, false)
    commit(inst, id, entry, false)
    if entry.schema.on_focus then entry.schema.on_focus(id) end
end

function TA.blur(inst)
    local id = inst._focus_ta
    if not id then return end
    inst._focus_ta = nil
    local entry = inst._nodes[id]
    if not entry then return end
    local st = entry.state
    st.focused = false
    st.tap_n = 0
    gui.set_color(st.frame, mk(entry.schema.border_color or inst.theme.textarea_border))
    pcall(gui.hide_keyboard)
    if st.custom then
        if entry.schema.clear_selection_on_blur then st.anchor = nil end
        reset_blink(st)
        apply_scroll(st)
    end
    if entry.schema.on_blur then entry.schema.on_blur(id) end
end

-- ════════════════════════════════════════════════════════════════
--  PUBLIC TEXT API  (wrapped by ui:set_value / ui:append_text)
-- ════════════════════════════════════════════════════════════════
function TA.set_text(inst, id, entry, text)
    local st = entry.state
    text = tostring(text or "")
    if st.custom then
        text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
        if not st.multiline then text = text:gsub("\n", " ") end
        st.chars  = u8_chars(text)
        st.cur, st.anchor, st.aff = #st.chars, nil, false
        relayout(st)
        if st.focused and st.editable then ensure_caret_visible(st) end
        apply_scroll(st)
        reset_blink(st)
        fire_change(inst, id, entry)
        notify(inst, id, entry)
    else
        st.text = text
        refresh(inst, entry, false)
        fire_change(inst, id, entry)
    end
    return st.text
end

function TA.append_text(inst, id, entry, text)
    local st = entry.state
    text = tostring(text or "")
    if st.custom then
        text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
        local was_end = (st.cur == #st.chars)
        local new = u8_chars(text)
        for i = 1, #new do st.chars[#st.chars + 1] = new[i] end
        if was_end then st.cur = #st.chars end
        relayout(st)
        if entry.schema.auto_scroll == true then st.scroll_y = st.max_scroll end
        apply_scroll(st)
        fire_change(inst, id, entry)
    else
        st.text = st.text .. text
        refresh(inst, entry, entry.schema.auto_scroll == true)
        fire_change(inst, id, entry)
    end
end

function TA.scroll_to_bottom(inst, entry)
    refresh(inst, entry, true)
end

-- Re-measure / re-wrap / redraw (dgui_tabview calls this when a tab panel
-- that was hidden while building becomes visible).
function TA.refresh_entry(inst, entry)
    if not entry or entry.widget_type ~= "textarea" then return end
    local st = entry.state
    recalibrate(st, true)
    refresh(inst, entry, false)
    if st.custom and st.focused then
        ensure_caret_visible(st)
        apply_scroll(st)
    end
end

-- ════════════════════════════════════════════════════════════════
--  CURSOR / SELECTION / CLIPBOARD METHODS
--  Reach them as  ui:textarea_<name>(id, ...)
--  All indices are codepoint POSITIONS (0 = before first char).
-- ════════════════════════════════════════════════════════════════
local M = {}
TA.methods = M

local function need_custom(entry) return entry.state.custom end
local function need_edit(entry) return entry.state.custom and entry.state.editable end

function M.get_text(inst, id, entry) return entry.state.text end

function M.get_selection(inst, id, entry)
    local st = entry.state
    if not st.custom then return "" end
    local lo, hi = sel_bounds(st)
    if not lo then return "" end
    return sub(st, lo + 1, hi)
end

function M.has_selection(inst, id, entry)
    return need_custom(entry) and sel_bounds(entry.state) ~= nil
end

function M.get_cursor(inst, id, entry)
    local st = entry.state
    if not st.custom then return 0, 1, 1 end
    local line, col = cursor_info(st)
    return st.cur, line, col
end

function M.get_selection_range(inst, id, entry)
    if not need_custom(entry) then return nil end
    return sel_bounds(entry.state)
end

function M.set_cursor(inst, id, entry, index)
    if not need_custom(entry) then return end
    local st = entry.state
    move_to(st, floor(tonumber(index) or 0), false, false)
    commit(inst, id, entry, false)
end

function M.set_selection(inst, id, entry, from, to)
    if not need_custom(entry) then return end
    local st = entry.state
    local n = #st.chars
    from = clamp(floor(tonumber(from) or 0), 0, n)
    to   = clamp(floor(tonumber(to) or 0), 0, n)
    st.anchor = (from ~= to) and from or nil
    st.cur, st.aff, st.goal_x = to, false, nil
    commit(inst, id, entry, false)
end

function M.clear_selection(inst, id, entry)
    if not need_custom(entry) then return end
    entry.state.anchor = nil
    commit(inst, id, entry, false)
end

function M.select_all(inst, id, entry)
    if not need_custom(entry) then return end
    M.set_selection(inst, id, entry, 0, #entry.state.chars)
end

function M.select_word(inst, id, entry, index)
    if not need_custom(entry) then return end
    local st = entry.state
    local p = clamp(floor(tonumber(index) or st.cur), 0, #st.chars)
    local idx = p + 1
    if not st.chars[idx] or st.chars[idx] == "\n" then idx = p end
    local lo, hi = word_range(st, idx)
    if lo then M.set_selection(inst, id, entry, lo, hi) end
end

function M.select_line(inst, id, entry, line)
    if not need_custom(entry) then return end
    local st = entry.state
    local k = line or logical_line_of(st, st.cur)
    local lo, hi = line_range(st, k)
    if lo then M.set_selection(inst, id, entry, lo, hi) end
end

function M.get_line(inst, id, entry, line)
    local st = entry.state
    if not st.custom then return "" end
    local k = line or logical_line_of(st, st.cur)
    local s, e = logical_bounds(st, k)
    if not s then return "" end
    return sub(st, s + 1, e)
end

function M.get_line_count(inst, id, entry)
    local st = entry.state
    if not st.custom then return 1 end
    return logical_line_of(st, #st.chars)
end

function M.insert(inst, id, entry, text)
    if not need_edit(entry) then return false end
    local st = entry.state
    local before = #st.chars
    local before_text = st.text
    insert_text_raw(st, text, entry.schema.max_length, st.multiline)
    local changed = (before ~= #st.chars) or (before_text ~= table.concat(st.chars))
    commit(inst, id, entry, changed)
    return changed
end

function M.delete_selection(inst, id, entry)
    if not need_edit(entry) then return "" end
    local st = entry.state
    local removed = M.get_selection(inst, id, entry)
    if removed ~= "" then
        delete_selection_raw(st)
        commit(inst, id, entry, true)
    end
    return removed
end

function M.delete_line(inst, id, entry, line)
    if not need_edit(entry) then return "" end
    local st = entry.state
    local k = line or logical_line_of(st, st.cur)
    local lo, hi = line_range(st, k)
    if not lo then return "" end
    local removed = sub(st, lo + 1, hi)
    remove_range(st, lo + 1, hi)
    st.cur, st.anchor, st.aff = lo, nil, false
    commit(inst, id, entry, true)
    return removed
end

function M.copy(inst, id, entry, all)
    local text = M.get_selection(inst, id, entry)
    if text == "" and all then text = entry.state.text end
    if text ~= "" then clip_set(text) end
    return text
end

function M.cut(inst, id, entry)
    if not need_edit(entry) then return "" end
    local text = M.get_selection(inst, id, entry)
    if text ~= "" then
        clip_set(text)
        M.delete_selection(inst, id, entry)
    end
    return text
end

function M.paste(inst, id, entry, text)
    return M.insert(inst, id, entry, text or clip_get())
end

-- Re-read the line height from the engine now (e.g. after changing the font)
function M.recalibrate(inst, id, entry)
    if not need_custom(entry) then return end
    recalibrate(entry.state, true)
    return entry.state.line_h, entry.state.line_src
end

TA.PUBLIC = {
    "get_text", "get_selection", "has_selection", "get_cursor",
    "get_selection_range", "set_cursor", "set_selection", "clear_selection",
    "select_all", "select_word", "select_line", "get_line", "get_line_count",
    "insert", "delete_selection", "delete_line", "copy", "cut", "paste",
    "recalibrate",
}

function TA.call(inst, id, name, ...)
    local entry = inst._nodes[id]
    if not entry or entry.widget_type ~= "textarea" then
        print("[dgui] textarea_" .. name .. "(): '" .. tostring(id) .. "' is not a textarea")
        return nil
    end
    return M[name](inst, id, entry, ...)
end

-- ════════════════════════════════════════════════════════════════
--  INPUT — keys
-- ════════════════════════════════════════════════════════════════
local function key_move(inst, id, entry, st, action_id)
    local lo, hi = sel_bounds(st)
    local n = #st.chars
    if action_id == KEY_LEFT then
        if lo and not shift_down then move_to(st, lo, false, false)
        else move_to(st, st.cur - 1, false, shift_down) end
    elseif action_id == KEY_RIGHT then
        if hi and not shift_down then move_to(st, hi, false, false)
        else move_to(st, st.cur + 1, false, shift_down) end
    elseif action_id == KEY_UP or action_id == KEY_DOWN then
        local li, x = caret_line_x(st)
        x = st.goal_x or x
        local tl = li + ((action_id == KEY_UP) and -1 or 1)
        if tl < 1 then
            move_to(st, 0, false, shift_down)
        elseif tl > #st.lines then
            move_to(st, n, false, shift_down)
        else
            local p, _, aff = hit_in_line(st, st.lines[tl], x)
            move_to(st, p, aff, shift_down, true)
        end
        st.goal_x = x
    elseif action_id == KEY_HOME then
        local L = st.lines[line_of(st, st.cur)]
        move_to(st, L.a - 1, false, shift_down)
    elseif action_id == KEY_END then
        local L = st.lines[line_of(st, st.cur)]
        move_to(st, L.b, not L.hard, shift_down)
    end
    commit(inst, id, entry, false)
end

function TA.on_key(inst, action_id, action)
    if action_id == KEY_SHIFT then
        if action.pressed then shift_down = true
        elseif action.released then shift_down = false end
        return false
    end

    local id = inst._focus_ta
    if not id then return false end
    local entry = inst._nodes[id]
    if not entry then inst._focus_ta = nil; return false end
    local st = entry.state
    if not st.custom then return false end
    local max_len = entry.schema.max_length

    if action_id == TEXT and action.text and action.text ~= "" then
        local add = action.text
        if add:find("\239\156[\128-\131]") then return true end   -- macOS arrow keys
        if add == "\n" or add == "\r" then
            if enter_bound or not st.multiline then return true end
        end
        insert_text_raw(st, add, max_len, st.multiline)
        commit(inst, id, entry, true)
        return true

    elseif action_id == MARKED then
        return true

    elseif action_id == KEY_BACK then
        if action.pressed or action.repeated then
            if sel_bounds(st) then
                delete_selection_raw(st)
                commit(inst, id, entry, true)
            elseif st.cur > 0 then
                remove_range(st, st.cur, st.cur)
                st.cur, st.aff = st.cur - 1, false
                commit(inst, id, entry, true)
            end
        end
        return true

    elseif action_id == KEY_DEL then
        if action.pressed or action.repeated then
            if sel_bounds(st) then
                delete_selection_raw(st)
                commit(inst, id, entry, true)
            elseif st.cur < #st.chars then
                remove_range(st, st.cur + 1, st.cur + 1)
                commit(inst, id, entry, true)
            end
        end
        return true

    elseif action_id == KEY_ENTER then
        enter_bound = true
        if (action.pressed or action.repeated) and st.multiline then
            insert_text_raw(st, "\n", max_len, true)
            commit(inst, id, entry, true)
        end
        return true

    elseif action_id == KEY_ESC then
        if action.pressed then TA.blur(inst) end
        return true

    elseif action_id == KEY_LEFT or action_id == KEY_RIGHT
    or action_id == KEY_UP or action_id == KEY_DOWN
    or action_id == KEY_HOME or action_id == KEY_END then
        if action.pressed or action.repeated then
            key_move(inst, id, entry, st, action_id)
        end
        return true
    end
    return false
end

-- ════════════════════════════════════════════════════════════════
--  INPUT — wheel
-- ════════════════════════════════════════════════════════════════
function TA.on_wheel(inst, delta, speed, ax, ay)
    for id, entry in pairs(inst._nodes) do
        if entry.widget_type == "textarea" then
            local st = entry.state
            if st.max_scroll > 0 and vis(st.clip) and gui.pick_node(st.clip, ax, ay) then
                st.scroll_y = clamp(st.scroll_y - delta * speed, 0, st.max_scroll)
                apply_scroll(st)
                return true
            end
        end
    end
    return false
end

-- ════════════════════════════════════════════════════════════════
--  INPUT — touch / mouse
-- ════════════════════════════════════════════════════════════════

-- Where inside the clip is the screen point (ax, ay)?  Bisects an invisible
-- probe box with gui.pick_node — correct under ANY parent scale, position or
-- adjust mode because it uses the same hit-testing as the rest of dragon-gui.
-- Returns x (right of the clip's left edge) and d (below its top edge) in
-- clip units, or nil when the point is outside the clip.
local function tap_to_clip(st, ax, ay)
    local p, cw, ch = st.hit_probe, st.clip_w, st.clip_h
    gui.set_position(p, v3(0, 0, 0))
    gui.set_enabled(p, true)
    gui.set_size(p, v3(cw, ch, 0))
    local x, d
    if gui.pick_node(p, ax, ay) then
        local lo, hi = 0, cw
        for _ = 1, 12 do
            local mid = (lo + hi) * 0.5
            gui.set_size(p, v3(max(mid, 0.01), ch, 0))
            if gui.pick_node(p, ax, ay) then hi = mid else lo = mid end
        end
        x = hi
        lo, hi = 0, ch
        for _ = 1, 12 do
            local mid = (lo + hi) * 0.5
            gui.set_size(p, v3(cw, max(mid, 0.01), 0))
            if gui.pick_node(p, ax, ay) then hi = mid else lo = mid end
        end
        d = hi
    end
    gui.set_enabled(p, false)
    return x, d
end

-- clip-local point (x right, y up/negative downward) or nil
local function to_local(st, ax, ay)
    local x, d = tap_to_clip(st, ax, ay)
    if not x then return nil end
    return x, -d
end

-- clip-local point → caret position, char index under point, line, soft-end
local function point_to_pos(st, lx, ly)
    local sc  = st.scale
    local lhs = st.line_h * sc
    local tx  = (lx - st.pad + st.scroll_x) / sc
    local yd  = top_y(st) - ly                 -- distance below the text top
    local li  = clamp(floor(yd / lhs) + 1, 1, #st.lines)
    local L   = st.lines[li]
    local p, ch, aff = hit_in_line(st, L, tx)
    dbg(("tap clip(%.1f,%.1f) text x=%.1f → line %d pos %d"):format(lx, ly, tx, li, p))
    return p, ch, li, aff
end

local function pointer_down(inst, id, entry, lx, ly)
    local st = entry.state
    local p, ch, _, aff = point_to_pos(st, lx, ly)

    local t = now()
    if st.tap_n > 0 and (t - st.tap_t) < MULTI_TAP_TIME
    and abs(lx - st.tap_x) < MULTI_TAP_DIST
    and abs(ly - st.tap_y) < MULTI_TAP_DIST then
        st.tap_n = st.tap_n + 1
    else
        st.tap_n = 1
    end
    st.tap_t, st.tap_x, st.tap_y = t, lx, ly

    if st.tap_n == 1 then
        local extend = shift_down and st.editable
        move_to(st, p, aff, extend)
        st.drag_anchor = st.anchor or p
    elseif st.tap_n == 2 then
        local lo, hi = word_range(st, ch)
        if not lo then lo, hi = p, p end
        st.anchor, st.cur, st.aff = (lo ~= hi) and lo or nil, hi, false
    elseif st.tap_n == 3 then
        local lo, hi = line_range(st, logical_line_of(st, p))
        if lo then st.anchor, st.cur, st.aff = lo, hi, false end
    else
        st.anchor, st.cur, st.aff = 0, #st.chars, false
        st.tap_n = 0
    end
    st.goal_x = nil
    commit(inst, id, entry, false)
end

local function keeps_focus(inst, ta_entry, ax, ay)
    local ids = ta_entry and ta_entry.schema.keep_focus_ids
    if not ids then return false end
    for _, wid in ipairs(ids) do
        local e = inst._nodes[wid]
        if e and e.node and vis(e.node) and gui.pick_node(e.node, ax, ay) then
            return true
        end
    end
    return false
end

function TA.on_touch(inst, ax, ay, gax, gay, action)
    if action.pressed then
        local hit_id, hit
        for id, entry in pairs(inst._nodes) do
            if entry.widget_type == "textarea" then
                local st = entry.state
                if vis(st.frame) and gui.pick_node(st.frame, ax, ay) then
                    hit_id, hit = id, entry
                    break
                end
            end
        end
        if inst._focus_ta and inst._focus_ta ~= hit_id then
            local cur = inst._nodes[inst._focus_ta]
            if not keeps_focus(inst, cur, ax, ay) then TA.blur(inst) end
        end
        if hit then
            local st = hit.state
            local interactive = st.editable or st.selectable or st.max_scroll > 0
            if interactive then
                local g = { start_x = gax, start_y = gay,
                    start_scroll = st.scroll_y, dragging = false }
                g.select_mode = st.custom and (st.editable or st.selectable)
                and st.drag_select
                st.gesture = g
                inst._active_ta = hit_id
                if st.custom and (st.editable or st.selectable) then
                    g.lx, g.ly = to_local(st, ax, ay)
                    if st.drag_select and g.lx then
                        if st.editable then TA.focus(inst, hit_id) end
                        pointer_down(inst, hit_id, hit, g.lx, g.ly)
                    end
                end
                return true
            end
        end
        return false
    end

    local aid = inst._active_ta
    if not aid then return false end
    local entry = inst._nodes[aid]
    local st    = entry and entry.state
    local g     = st and st.gesture
    if not g then inst._active_ta = nil; return false end

    if action.released then
        if not g.dragging and st.custom and (st.editable or st.selectable)
        and not st.drag_select and g.lx then
            if st.editable then TA.focus(inst, aid) end
            pointer_down(inst, aid, entry, g.lx, g.ly)
        end
        st.gesture, inst._active_ta = nil, nil
        return true
    end

    if abs(gay - g.start_y) > DRAG_THRESHOLD or abs(gax - g.start_x) > DRAG_THRESHOLD then
        g.dragging = true
    end

    if g.select_mode then
        if g.dragging and st.tap_n == 1 then
            local lx, ly = to_local(st, ax, ay)
            if lx then
                local p, _, _, aff = point_to_pos(st, lx, ly)
                st.anchor = st.drag_anchor
                st.cur, st.aff = p, aff
                if st.anchor == st.cur then st.anchor = nil end
                commit(inst, aid, entry, false)
            end
        end
    elseif g.dragging and st.max_scroll > 0 then
        st.scroll_y = clamp(g.start_scroll + (gay - g.start_y) / (inst._content_scale or 1),
            0, st.max_scroll)
        apply_scroll(st)
    end
    return true
end

return TA