-- ============================================================
--  dragon-gui/dgui_anim.lua
--  Reusable animation helpers for press / release / tap / thumb.
--  All functions take the target node and the theme table so they
--  work with any instance without needing a self reference.
-- ============================================================

local A = {}

function A.press_down(node, theme)
    gui.animate(node, "scale",
        vmath.vector3(theme.anim_press_scale, theme.anim_press_scale, 1),
        gui.EASING_OUTQUAD, theme.anim_press_dur, 0)
end

function A.press_up(node, theme)
    gui.animate(node, "scale",
        vmath.vector3(theme.anim_release_scale, theme.anim_release_scale, 1),
        gui.EASING_OUTQUAD, theme.anim_bounce_dur, 0,
        function()
            gui.animate(node, "scale",
                vmath.vector3(1, 1, 1),
                gui.EASING_OUTQUAD, theme.anim_settle_dur, 0)
        end)
end

-- Shorthand: press-down then immediately bounce back (for taps, not holds).
function A.tap(node, theme)
    A.press_down(node, theme)
    gui.animate(node, "scale",
        vmath.vector3(theme.anim_release_scale, theme.anim_release_scale, 1),
        gui.EASING_OUTQUAD, theme.anim_bounce_dur, theme.anim_press_dur,
        function()
            gui.animate(node, "scale",
                vmath.vector3(1, 1, 1),
                gui.EASING_OUTQUAD, theme.anim_settle_dur, 0)
        end)
end

function A.thumb_grab(node)
    gui.animate(node, "scale", vmath.vector3(1.3, 1.3, 1), gui.EASING_OUTQUAD, 0.12, 0)
end

function A.thumb_release(node)
    gui.animate(node, "scale", vmath.vector3(1, 1, 1), gui.EASING_OUTBOUNCE, 0.18, 0)
end

return A
