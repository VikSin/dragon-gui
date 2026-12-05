-- ============================================================
--  dragon-gui/dgui_helpers.lua
--  Primitive helpers shared across every dragon-gui module.
--  No state, no dependencies on other dragon-gui files.
-- ============================================================

local H = {}

-- ── Math / vector shorthands ─────────────────────────────────
function H.v3(x, y, z) return vmath.vector3(x, y, z or 0) end
function H.v4(r, g, b, a) return vmath.vector4(r, g, b, a or 1) end

-- ── Colour parsing ────────────────────────────────────────────
-- Accepts: "#RRGGBB", "#RRGGBBAA", {r,g,b[,a]}, or a vmath.vector4.
function H.mk_color(c)
    if type(c) == "string" then
        local s = c:sub(2)
        local r = tonumber(s:sub(1,2), 16) / 255
        local g = tonumber(s:sub(3,4), 16) / 255
        local b = tonumber(s:sub(5,6), 16) / 255
        local a = (#s >= 8) and tonumber(s:sub(7,8), 16) / 255 or 1
        return H.v4(r, g, b, a)
    elseif type(c) == "table" then
        return H.v4(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1)
    end
    return c  -- already a vector4
end

-- Multiply RGB by factor f, keep alpha.
function H.dim_color(col, f)
    local c = H.mk_color(col)
    return H.v4(c.x * f, c.y * f, c.z * f, c.w)
end

-- ── Texture helper ────────────────────────────────────────────
-- Safely call gui.play_flipbook; silently swallows errors (e.g.
-- texture atlas not found at edit-time).
function H.try_flipbook(node, animation, atlas)
    if not node or not animation then
        return
    end

    -- Ensure the node uses the correct atlas (default "ui_assets";
    -- icons pass theme.icon_atlas).
    gui.set_texture(node, hash(atlas or "ui_assets"))

    -- Avoid unnecessary calls.
    if gui.get_flipbook(node) ~= animation then
        gui.play_flipbook(node, animation)
    end
end

-- ── Text size helper ───────────────────────────────────────────
-- Real measured size of a text node (gui.get_text_metrics_from_node),
-- falling back to a rough per-character estimate.
function H.text_size(node, str, char_w)
    -- Current engines: resource.get_text_metrics(font_resource, text, options)
    -- (gui.get_text_metrics / get_text_metrics_from_node are gone from the GUI API)
    if resource and resource.get_text_metrics then
        local ok, m = pcall(function()
            local font = gui.get_font_resource(gui.get_font(node))
            local text = str
            if text == nil then text = gui.get_text(node) end
            local wrap = gui.get_line_break(node)
            return resource.get_text_metrics(font, text, {
                width      = wrap and gui.get_size(node).x or 0,
                line_break = wrap and true or false,
                leading    = gui.get_leading(node),
                tracking   = gui.get_tracking(node),
            })
        end)
        if ok and m and m.width then return m.width, m.height end
    end
    -- very old engines
    if gui.get_text_metrics_from_node then
        local ok, m = pcall(gui.get_text_metrics_from_node, node)
        if ok and m and m.width then return m.width, m.height end
    end
    return #(str or "") * (char_w or 10), 20
end

-- ── Window-aware virtual height ────────────────────────────────
-- Converts the real OS window height (pixels, from window.get_size)
-- into GUI virtual units, using the fixed virtual WIDTH as the
-- scale anchor (mirrors the per-axis scale_x/scale_y convention
-- already used for touch-input mapping in dgui_input.lua).
--
-- NOTE: this must NOT be written as `inst._gui_h / wh * wh` — that
-- algebraically collapses back to the fixed design height no matter
-- what `wh` is. Scrollviews/tabviews never grew
-- past the design-canvas height, so on devices taller than the
-- design canvas, content got clipped early and leftover window
-- space showed through below the widget as unfilled background.
--
-- Instead we scale the real window height by (design width / real
-- window width), so a taller/narrower window genuinely yields more
-- virtual vertical space and layouts can fill the real screen.
function H.window_virtual_height(inst)
    local ok, ww, wh = pcall(window.get_size)
    if ok and ww and wh and ww > 0 and wh > 0 then
        local scale = inst._gui_w / ww
        return wh * scale
    end
    return inst._gui_h
end

-- ── Node visibility walk ──────────────────────────────────────
-- gui.pick_node() ignores gui.set_enabled() on parent nodes.
-- Walk the ancestor chain and return false if ANY ancestor is
-- disabled — this is THE fix for ghost input on hidden tab panels.
function H.is_node_visible(node)
    local n = node
    while n do
        if not gui.is_enabled(n) then return false end
        local ok, parent = pcall(gui.get_parent, n)
        if not ok or parent == nil then break end
        n = parent
    end
    return true
end

-- ── Node factory helpers ──────────────────────────────────────
-- These replicate the inst:_box / inst:_text helpers but as plain
-- functions so they can be used in sub-modules without needing the
-- full instance.  The instance variants simply delegate here.

function H.make_box(id, pos, size, col, parent, root, pivot_offset)
    local n = gui.new_box_node(pos, size)
    gui.set_id(n, id)
    gui.set_color(n, H.mk_color(col or "#e8efe4"))
    gui.set_pivot(n, gui.PIVOT_NW)
    gui.set_xanchor(n, gui.ANCHOR_NONE)
    gui.set_yanchor(n, gui.ANCHOR_NONE)
    gui.set_parent(n, parent or root, false)
    if not parent and pivot_offset then
        gui.set_position(n, pos + pivot_offset)
    end
    return n
end

function H.make_text(id, str, pos, col, font, parent, default_font)
    local n = gui.new_text_node(pos, str or "")
    gui.set_id(n, id)
    gui.set_color(n, H.mk_color(col or "#2d3b29"))
    gui.set_font(n, font or default_font or "default")
    gui.set_pivot(n, gui.PIVOT_W)
    gui.set_xanchor(n, gui.ANCHOR_NONE)
    gui.set_yanchor(n, gui.ANCHOR_NONE)
    gui.set_parent(n, parent, false)
    return n
end

return H