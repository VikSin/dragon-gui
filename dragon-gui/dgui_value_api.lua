-- ============================================================
--  dragon-gui/dgui_value_api.lua
--  Public value API: get_value, get_values, set_value, on_change.
--  Also contains the legacy get() / set() compatibility shims.
--  Mixed into the main M instance by dragon-gui.
-- ============================================================

local H  = require("dragon-gui.dgui_helpers")
local RF = require("dragon-gui.dgui_reflow")
local TV = require("dragon-gui.dgui_tabview")
local mk = H.mk_color
local v3 = H.v3
local fb = H.try_flipbook
local IC = require("dragon-gui.dgui_icon")
local TA = require("dragon-gui.dgui_textarea")
local TX = require("dragon-gui.dgui_text")

local VA = {}

-- ── Canonical value extractor ─────────────────────────────────
local function _extract(wt, st)
    if     wt == "slider"      then return st.value
    elseif wt == "checkbox"    then return st.checked
    elseif wt == "toggle"      then return st.on
    elseif wt == "radio"       then return st.selected
    elseif wt == "buttongroup" then return st.selected
    elseif wt == "dropdown"    then return st.selected
    elseif wt == "tabview"     then return st.active_tab
    elseif wt == "accordion"   then return st.active_section
    elseif wt == "scrollview"  then return st.scroll_y
    elseif wt == "text_input"  then return st.text
    elseif wt == "textarea"    then return st.text
    end
    return nil
end

-- ── get_value(id) ─────────────────────────────────────────────
function VA.get_value(inst, id)
    local entry = inst._nodes[id]
    if not entry then
        print("[dgui] get_value(): no widget '" .. tostring(id) .. "'")
        return nil
    end
    return _extract(entry.widget_type, entry.state)
end

-- ── get_values() ──────────────────────────────────────────────
function VA.get_values(inst)
    local out = {}
    for id, entry in pairs(inst._nodes) do
        local v = _extract(entry.widget_type, entry.state)
        if v ~= nil then out[id] = v end
    end
    return out
end

-- Label text through the rich-text pipeline; wrapped labels re-measure
-- their height and reflow the parent containers.
function VA._set_label(inst, id, entry, text)
    local st = entry.state
    st.text = text
    inst:_rich(entry.node, text, st.topts)
    if st.auto_h then
        local _, th = H.text_size(entry.node, TX.visible(inst, text, st.topts))
        local nh = math.max(math.floor(28 * st.scale + 0.5), math.floor(th * st.scale + 0.5))
        if nh ~= entry.size.h then
            entry.size.h = nh
            inst:_reflow_chain(id)
        end
    end
end

-- ── set_value(id, value) ──────────────────────────────────────
function VA.set_value(inst, id, value)
    local entry = inst._nodes[id]
    if not entry then
        print("[dgui] set_value(): no widget '" .. tostring(id) .. "'")
        return
    end
    local wt          = entry.widget_type
    local st          = entry.state
    local fired_value = value
    local theme       = inst.theme

    -- ── Slider ────────────────────────────────────────────────
    if wt == "slider" then
        local val = math.max(st.min, math.min(st.max, value))
        if st.step > 0 then
            val = st.min + math.floor((val - st.min) / st.step + 0.5) * st.step
        end
        local pct = (st.max > st.min) and (val - st.min) / (st.max - st.min) or 0
        st.value = val; st.pct = pct; fired_value = val
        local tsz = gui.get_size(entry.node)
        gui.set_size(st.fill_node, v3(math.max(0, tsz.x * pct), tsz.y, 0))
        gui.set_position(st.thumb_node,
            v3(tsz.x * pct, gui.get_position(st.thumb_node).y, 0))
        if st.val_node then gui.set_text(st.val_node, tostring(math.floor(val))) end
        if entry.schema.on_change then entry.schema.on_change(id, val) end

    -- ── Checkbox ──────────────────────────────────────────────
    elseif wt == "checkbox" then
        st.checked = (value == true); fired_value = st.checked
        gui.animate(st.box, "color",
            mk(st.checked and theme.check_bg_on or theme.check_bg),
            gui.EASING_OUTQUAD, 0.12, 0)
        gui.set_enabled(st.mark, st.checked)
        if entry.schema.on_change then entry.schema.on_change(id, st.checked) end

    -- ── Toggle ────────────────────────────────────────────────
    elseif wt == "toggle" then
        st.on = (value == true); fired_value = st.on
        if entry.schema.on_change then entry.schema.on_change(id, st.on) end

    -- ── Radio ─────────────────────────────────────────────────
    elseif wt == "radio" then
        st.selected = value; fired_value = value
        for _, item in ipairs(st.item_nodes) do
            local is_s = (item.value == value)
            gui.animate(item.ring, "color",
                mk(is_s and theme.primary or theme.check_bg),
                gui.EASING_OUTQUAD, 0.12, 0)
            gui.set_enabled(item.dot, is_s)
        end
        if entry.schema.on_change then entry.schema.on_change(id, value) end

    -- ── Buttongroup ───────────────────────────────────────────
    elseif wt == "buttongroup" then
        st.selected = value; fired_value = value
        for _, bn in ipairs(st.btn_nodes) do
            local is_s = (bn.value == value)
            gui.animate(bn.node, "color",
                mk(is_s and theme.btngroup_sel or theme.btngroup_idle),
                gui.EASING_OUTQUAD, 0.1, 0)
            gui.animate(bn.lbl, "color",
                mk(is_s and theme.btngroup_sel_fg or theme.btngroup_idle_fg),
                gui.EASING_OUTQUAD, 0.1, 0)
            if bn.opt_texture then     fb(bn.node, bn.opt_texture)
            elseif is_s then           fb(bn.node, bn.sel_texture)
            else                       fb(bn.node, bn.idle_texture) end
        end
        if entry.schema.on_change then entry.schema.on_change(id, value) end

    -- ── Tabview ───────────────────────────────────────────────
    elseif wt == "tabview" then
        fired_value = value
        TV.select_tab(entry, value, theme)
        -- on_tab_change already fired inside select_tab

    -- ── Accordion ─────────────────────────────────────────────
    -- value = section_id → open that section, close others
    -- value = nil        → close all sections
    elseif wt == "accordion" then
        fired_value = value
        for _, sec_id in ipairs(st.section_order) do
            local sec      = st.sections[sec_id]
            local open_now = (sec_id == value)
            sec.is_open    = open_now
            gui.set_enabled(sec.content, open_now)
            gui.set_text(sec.arrow, open_now and "v" or ">")
            gui.set_color(sec.bar, mk(open_now and theme.accordion_bg_open or theme.accordion_bg))
            fb(sec.bar, open_now and sec.bar_open_texture or sec.bar_idle_texture)
        end
        st.active_section = value
        RF.accordion_relayout(entry)

        -- Propagate height change to parent scrollview if any
        local ctype, _, centry = RF.find_parent_container(inst, id)
        if ctype == "scrollview" then RF.sv_reflow(inst, centry) end

        if entry.schema.on_toggle then
            for _, sec_id in ipairs(st.section_order) do
                entry.schema.on_toggle(sec_id, st.sections[sec_id].is_open)
            end
        end
        if value and entry.schema.on_section_change then
            entry.schema.on_section_change(value)
        end

    -- ── Scrollview ────────────────────────────────────────────
    elseif wt == "scrollview" then
        st.scroll_y = math.max(0, math.min(st.max_scroll, value))
        fired_value = st.scroll_y
        RF.sv_apply_scroll(st)

    -- ── Textarea ──────────────────────────────────────────────
    -- set_value fires the textarea's own on_change + global hook
    -- inside TA.set_text, so return here (no double fire).
    elseif wt == "textarea" then
        TA.set_text(inst, id, entry, value)
        return

    -- ── Label / Button text (no value semantics) ──────────────
    elseif wt == "label" then
        VA._set_label(inst, id, entry, tostring(value)); return

    elseif wt == "button" then
        if st.content then
            IC.set_text(st.content, tostring(value))
        else
            local ok, lbl = pcall(gui.get_node, id .. "_lbl")
            if ok then gui.set_text(lbl, tostring(value)) end
        end
        return

    else
        print("[dgui] set_value(): unsupported widget type '" .. wt .. "'")
        return
    end

    -- Global change hook
    if inst._global_on_change then
        inst._global_on_change(id, wt, fired_value)
    end
end

-- ── on_change(fn) ─────────────────────────────────────────────
function VA.on_change(inst, fn)
    inst._global_on_change = fn
end

-- ════════════════════════════════════════════════════════════════
--  Legacy compatibility
-- ════════════════════════════════════════════════════════════════

function VA.get(inst, id)
    local e = inst._nodes[id]
    return e and e.state or nil
end

function VA.set(inst, id, props)
    local entry = inst._nodes[id]
    if not entry then
        print("[dgui] set(): no widget '" .. tostring(id) .. "'")
        return
    end
    local wt = entry.widget_type
    for k, v in pairs(props) do
        if k == "text" then
            if wt == "label" then
                VA._set_label(inst, id, entry, tostring(v))
            elseif wt == "button" then
                if entry.state.content then
                    IC.set_text(entry.state.content, v)
                else
                    local ok, lbl = pcall(gui.get_node, id .. "_lbl")
                    if ok then gui.set_text(lbl, v) end
                end
            end
        elseif k == "value"      then VA.set_value(inst, id, v)
        elseif k == "scroll_y"   and wt == "scrollview" then VA.set_value(inst, id, v)
        elseif k == "active_tab" and wt == "tabview"    then VA.set_value(inst, id, v)
        elseif k == "color"   then gui.set_color(entry.node, mk(v))
        elseif k == "enabled" then gui.set_enabled(entry.node, v)
        end
    end
end

return VA
