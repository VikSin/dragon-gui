-- ============================================================
--  dragon-gui/dgui_color_api.lua
--  Color API: set_color, reset_color, set_header_enabled for widgets.
--  Allows runtime color changes and enable/disable for header buttons.
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local mk = H.mk_color
local v4 = H.v4
local dim = H.dim_color

local CA = {}

-- ── Internal: store original colors on first set_color call ───
local function _ensure_orig_colors(entry)
	if entry._orig_colors then return end
	entry._orig_colors = {}

	local st = entry.state
	local wt = entry.widget_type

	if wt == "button" then
		entry._orig_colors.node = gui.get_color(entry.node)
	elseif wt == "slider" then
		entry._orig_colors.fill = gui.get_color(st.fill_node)
		entry._orig_colors.thumb = gui.get_color(st.thumb_node)
	elseif wt == "checkbox" then
		entry._orig_colors.box = gui.get_color(st.box)
		entry._orig_colors.mark = gui.get_color(st.mark)
	elseif wt == "radio" then
		for i, item in ipairs(st.item_nodes or {}) do
			entry._orig_colors["ring_" .. i] = gui.get_color(item.ring)
			entry._orig_colors["dot_" .. i] = gui.get_color(item.dot)
		end
	elseif wt == "buttongroup" then
		for i, bn in ipairs(st.btn_nodes or {}) do
			entry._orig_colors["btn_" .. i] = gui.get_color(bn.node)
			entry._orig_colors["lbl_" .. i] = gui.get_color(bn.lbl)
		end
	elseif wt == "accordion" then
		for sec_id, sec in pairs(st.sections or {}) do
			entry._orig_colors["bar_" .. sec_id] = gui.get_color(sec.bar)
		end
	end
end

-- ── set_color(id, color) ──────────────────────────────────────
function CA.set_color(inst, id, color)
	if id == "header" then
		CA._set_header_color(inst, color)
		return
	end

	if inst._header then
		for _, eb in ipairs(inst._header.extra_btns or {}) do
			if eb.def.id == id then
				CA._set_header_btn_color(inst, id, color)
				return
			end
		end
		if id == "close" or id == "dgui_header_close" then
			CA._set_header_close_color(inst, color)
			return
		end
	end

	local entry = inst._nodes[id]
	if not entry then
		print("[dgui] set_color(): no widget '" .. tostring(id) .. "'")
		return
	end

	_ensure_orig_colors(entry)

	local c = mk(color)
	local wt = entry.widget_type
	local st = entry.state

	if wt == "button" then
		gui.set_color(entry.node, c)
		st.orig_color = c

	elseif wt == "slider" then
		gui.set_color(st.fill_node, c)
		gui.set_color(st.thumb_node, c)
		st._custom_color = c

	elseif wt == "checkbox" then
		gui.set_color(st.box, c)
		st._custom_color = c
		if st.checked then
			gui.set_color(st.mark, v4(1, 1, 1, 1))
		end

	elseif wt == "radio" then
		st._custom_color = c
		for i, item in ipairs(st.item_nodes or {}) do
			if item.value == st.selected then
				gui.set_color(item.ring, c)
				gui.set_color(item.dot, c)
			end
		end

	elseif wt == "buttongroup" then
		st._custom_color = c
		for i, bn in ipairs(st.btn_nodes or {}) do
			if bn.value == st.selected then
				gui.set_color(bn.node, c)
				gui.set_color(bn.lbl, v4(1, 1, 1, 1))
			end
		end

	elseif wt == "accordion" then
		st._custom_color = c
		for sec_id, sec in pairs(st.sections or {}) do
			if sec.is_open then
				gui.set_color(sec.bar, c)
			end
		end

	else
		print("[dgui] set_color(): unsupported widget type '" .. wt .. "'")
	end
end

-- ── Internal: set all header colors ───────────────────────────
function CA._set_header_color(inst, color)
	local c = mk(color)
	if not inst._header then return end
	local hdr = inst._header

	if not hdr._orig_colors then
		hdr._orig_colors = {}
		hdr._orig_colors.bar = gui.get_color(hdr.bar)
		if hdr.close_btn then
			hdr._orig_colors.close = gui.get_color(hdr.close_btn)
		end
		for i, eb in ipairs(hdr.extra_btns or {}) do
			local bid = eb.def.id or "btn_" .. i
			hdr._orig_colors[bid] = gui.get_color(eb.node)
		end
	end

	gui.set_color(hdr.bar, c)
	hdr._custom_color = c

	if hdr.close_btn then
		gui.set_color(hdr.close_btn, c)
		hdr.close_orig_col = c
	end

	for _, eb in ipairs(hdr.extra_btns or {}) do
		gui.set_color(eb.node, c)
		eb.orig_col = c
	end
end

-- ── Internal: set single header button color ──────────────────
function CA._set_header_btn_color(inst, btn_id, color)
	local c = mk(color)
	if not inst._header then return end
	local hdr = inst._header

	if not hdr._orig_colors then
		hdr._orig_colors = {}
		hdr._orig_colors.bar = gui.get_color(hdr.bar)
		if hdr.close_btn then
			hdr._orig_colors.close = gui.get_color(hdr.close_btn)
		end
		for i, eb in ipairs(hdr.extra_btns or {}) do
			local bid = eb.def.id or "btn_" .. i
			hdr._orig_colors[bid] = gui.get_color(eb.node)
		end
	end

	for _, eb in ipairs(hdr.extra_btns or {}) do
		if eb.def.id == btn_id then
			gui.set_color(eb.node, c)
			eb.orig_col = c
			return
		end
	end
end

-- ── Internal: set close button color ──────────────────────────
function CA._set_header_close_color(inst, color)
	local c = mk(color)
	if not inst._header or not inst._header.close_btn then return end
	local hdr = inst._header

	if not hdr._orig_colors then
		hdr._orig_colors = {}
		hdr._orig_colors.bar = gui.get_color(hdr.bar)
		if hdr.close_btn then
			hdr._orig_colors.close = gui.get_color(hdr.close_btn)
		end
		for i, eb in ipairs(hdr.extra_btns or {}) do
			local bid = eb.def.id or "btn_" .. i
			hdr._orig_colors[bid] = gui.get_color(eb.node)
		end
	end

	gui.set_color(hdr.close_btn, c)
	hdr.close_orig_col = c
end

-- ── reset_color(id) ─────────────────────────────────────────
function CA.reset_color(inst, id)
	if id == nil then
		for _, entry in pairs(inst._nodes) do
			CA._reset_widget_color(inst, entry)
		end
		CA._reset_header_color(inst)
		return
	end

	if id == "header" then
		CA._reset_header_color(inst)
		return
	end

	if inst._header then
		for _, eb in ipairs(inst._header.extra_btns or {}) do
			if eb.def.id == id then
				CA._reset_header_btn_color(inst, id)
				return
			end
		end
		if id == "close" or id == "dgui_header_close" then
			CA._reset_header_close_color(inst)
			return
		end
	end

	local entry = inst._nodes[id]
	if not entry then
		print("[dgui] reset_color(): no widget '" .. tostring(id) .. "'")
		return
	end

	CA._reset_widget_color(inst, entry)
end

-- ── Internal: reset single widget ────────────────────────────
function CA._reset_widget_color(inst, entry)
	if not entry._orig_colors then return end

	local st = entry.state
	local wt = entry.widget_type

	if wt == "button" then
		gui.set_color(entry.node, entry._orig_colors.node)
		st.orig_color = entry._orig_colors.node

	elseif wt == "slider" then
		gui.set_color(st.fill_node, entry._orig_colors.fill)
		gui.set_color(st.thumb_node, entry._orig_colors.thumb)
		st._custom_color = nil

	elseif wt == "checkbox" then
		gui.set_color(st.box, entry._orig_colors.box)
		st._custom_color = nil
		if entry._orig_colors.mark then
			gui.set_color(st.mark, entry._orig_colors.mark)
		end

	elseif wt == "radio" then
		st._custom_color = nil
		for i, item in ipairs(st.item_nodes or {}) do
			local orig_ring = entry._orig_colors["ring_" .. i]
			local orig_dot = entry._orig_colors["dot_" .. i]
			if orig_ring then gui.set_color(item.ring, orig_ring) end
			if orig_dot then gui.set_color(item.dot, orig_dot) end
		end

	elseif wt == "buttongroup" then
		st._custom_color = nil
		for i, bn in ipairs(st.btn_nodes or {}) do
			local orig_btn = entry._orig_colors["btn_" .. i]
			local orig_lbl = entry._orig_colors["lbl_" .. i]
			if orig_btn then gui.set_color(bn.node, orig_btn) end
			if orig_lbl then gui.set_color(bn.lbl, orig_lbl) end
		end

	elseif wt == "accordion" then
		st._custom_color = nil
		for sec_id, sec in pairs(st.sections or {}) do
			local orig_bar = entry._orig_colors["bar_" .. sec_id]
			if orig_bar then gui.set_color(sec.bar, orig_bar) end
		end
	end
end

-- ── Internal: reset all header colors ─────────────────────────
function CA._reset_header_color(inst)
	if not inst._header or not inst._header._orig_colors then return end
	local hdr = inst._header
	local oc = hdr._orig_colors

	if oc.bar then gui.set_color(hdr.bar, oc.bar) end

	if hdr.close_btn and oc.close then
		gui.set_color(hdr.close_btn, oc.close)
		hdr.close_orig_col = oc.close
	end

	for _, eb in ipairs(hdr.extra_btns or {}) do
		local bid = eb.def.id or "btn"
		if oc[bid] then
			gui.set_color(eb.node, oc[bid])
			eb.orig_col = oc[bid]
		end
	end

	hdr._custom_color = nil
end

-- ── Internal: reset single header button ──────────────────────
function CA._reset_header_btn_color(inst, btn_id)
	if not inst._header or not inst._header._orig_colors then return end
	local hdr = inst._header
	local oc = hdr._orig_colors

	for _, eb in ipairs(hdr.extra_btns or {}) do
		if eb.def.id == btn_id then
			if oc[btn_id] then
				gui.set_color(eb.node, oc[btn_id])
				eb.orig_col = oc[btn_id]
			end
			return
		end
	end
end

-- ── Internal: reset close button ──────────────────────────────
function CA._reset_header_close_color(inst)
	if not inst._header or not inst._header._orig_colors then return end
	local hdr = inst._header
	local oc = hdr._orig_colors

	if hdr.close_btn and oc.close then
		gui.set_color(hdr.close_btn, oc.close)
		hdr.close_orig_col = oc.close
	end
end

-- ════════════════════════════════════════════════════════════════
--  HEADER ENABLE / DISABLE API
-- ════════════════════════════════════════════════════════════════

-- ── set_header_enabled(id, enabled) ─────────────────────────
-- Enable or disable a specific header button by its def.id.
-- When disabled: dims the color to 40% opacity, sets enabled=false,
-- and blocks input.
-- When enabled: restores original color and allows input.
--
-- id       = button def.id (e.g. "apply", "reset", "close")
-- enabled  = true to enable, false to disable
function CA.set_header_enabled(inst, id, enabled)
	if not inst._header then
		print("[dgui] set_header_enabled(): no header built")
		return
	end

	local hdr = inst._header
	local target = nil
	local is_close = false

	-- Find the button
	if id == "close" or id == "dgui_header_close" then
		target = hdr.close_btn
		is_close = true
	else
		for _, eb in ipairs(hdr.extra_btns or {}) do
			if eb.def.id == id then
				target = eb.node
				break
			end
		end
	end

	if not target then
		print("[dgui] set_header_enabled(): no header button '" .. tostring(id) .. "'")
		return
	end

	-- Store original colors and state on first call
	if not hdr._enable_state then
		hdr._enable_state = {}
	end

	local es = hdr._enable_state

	if enabled then
		-- ENABLE: restore original color
		if is_close then
			-- Close button: use close_orig_col
			gui.set_color(target, hdr.close_orig_col or mk(inst.theme.danger))
			es.close_disabled = false
		else
			-- Extra button: find and restore orig_col
			for _, eb in ipairs(hdr.extra_btns or {}) do
				if eb.def.id == id then
					gui.set_color(target, eb.orig_col or mk(eb.def.color or inst.theme.primary))
					es[id] = false
					break
				end
			end
		end
		gui.set_enabled(target, true)

	else
		-- DISABLE: dim to 40% of original color
		if is_close then
			if not es.close_disabled then
				es.close_orig_for_disable = gui.get_color(target)
			end
			local c = es.close_orig_for_disable or hdr.close_orig_col or mk(inst.theme.danger)
			gui.set_color(target, dim(c, 0.4))
			es.close_disabled = true
		else
			for _, eb in ipairs(hdr.extra_btns or {}) do
				if eb.def.id == id then
					if not es[id] then
						es[id .. "_orig"] = gui.get_color(target)
					end
					local c = es[id .. "_orig"] or eb.orig_col or mk(eb.def.color or inst.theme.primary)
					gui.set_color(target, dim(c, 0.4))
					es[id] = true
					break
				end
			end
		end
		gui.set_enabled(target, false)
	end
end

-- ── set_header_buttons_enabled(enabled) ─────────────────────
-- Enable or disable ALL header buttons at once (including close).
-- Useful when no prop is selected.
function CA.set_header_buttons_enabled(inst, enabled)
	if not inst._header then return end

	local hdr = inst._header

	-- Disable/enable close button
	if hdr.close_btn then
		CA.set_header_enabled(inst, "close", enabled)
	end

	-- Disable/enable all extra buttons
	for _, eb in ipairs(hdr.extra_btns or {}) do
		if eb.def.id then
			CA.set_header_enabled(inst, eb.def.id, enabled)
		end
	end
end

-- ── is_header_button_enabled(id) ────────────────────────────
-- Returns true if the header button is currently enabled.
function CA.is_header_button_enabled(inst, id)
	if not inst._header or not inst._header._enable_state then
		return true  -- default: enabled
	end

	local es = inst._header._enable_state

	if id == "close" or id == "dgui_header_close" then
		return not es.close_disabled
	end

	return not es[id]
end

return CA