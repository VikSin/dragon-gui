-- ============================================================
--  dragon-gui/dgui_theme.lua
--  Default light/sage theme.  Copy and mutate on the instance:
--    local t = self.ui.theme
--    t.primary = "#ff0000"
-- ============================================================

return {
    bg            = "#f0f4ee",
    surface       = "#e8efe4",
    surface2      = "#dde8d8",
    border        = "#b8ccb0",
    divider       = "#c8d8c0",
    primary       = "#5b8c5a",
    primary_dark  = "#3d6b3c",
    primary_fg    = "#ffffff",
    accent        = "#f4a261",
    danger        = "#e05555",
    success       = "#3da86a",
    text          = "#2d3b29",
    text_muted    = "#7a9471",
    text_on_primary = "#ffffff",
    font          = "default",

    -- Button
    btn_h         = 56,

    -- Slider
    slider_h      = 10,
    slider_r      = 18,
    slider_track  = "#c8d8c0",
    slider_fill   = "#5b8c5a",

    -- Header bar
    header_h      = 60,
    header_bg     = "#dde8d8",
    header_text   = "#2d3b29",
    header_border = "#b8ccb0",

    -- Scrollbar
    scrollbar_w   = 6,
    scrollbar_bg  = "#c8d8c0",
    scrollbar_fg  = "#5b8c5a",

    -- Tabs
    tab_h             = 60,
    tab_bg            = "#dde8d8",
    tab_bg_active     = "#f0f4ee",
    tab_indicator     = "#5b8c5a",
    tab_indicator_h   = 3,
    tab_text          = "#7a9471",
    tab_text_active   = "#2d3b29",
    tab_icon_size     = 28,

    -- Accordion
    accordion_h       = 52,
    accordion_bg      = "#e8efe4",
    accordion_bg_open = "#dde8d8",
    accordion_text    = "#2d3b29",
    accordion_border  = "#b8ccb0",

    -- Button group
    btngroup_h        = 48,
    btngroup_sel      = "#5b8c5a",
    btngroup_sel_fg   = "#ffffff",
    btngroup_idle     = "#e8efe4",
    btngroup_idle_fg  = "#5b8c5a",
    btngroup_border   = "#b8ccb0",

    -- Checkbox / Radio
    check_size        = 28,
    check_bg          = "#e8efe4",
    check_bg_on       = "#5b8c5a",
    check_border      = "#b8ccb0",
    check_mark        = "#ffffff",
    radio_size        = 28,
    radio_dot_size    = 14,

    -- Rich text (see dgui_text.lua)
    rich_text         = true,   -- text may contain Defold markup; widget `rich=false` opts out
    text_scale        = 1,      -- global text scale
    text_styles       = {       -- named presets for `text_style = "name"`
        title    = "<size=135%>",
        subtitle = "<size=115%><color=#3d6b3c>",
        small    = "<size=80%>",
        big      = "<size=150%>",
        muted    = "<color=#7a9471>",
        accent   = "<color=#f4a261>",
        danger   = "<color=#e05555>",
        success  = "<color=#3da86a>",
        outlined = "<outline size=1 color=#000000>",
        shadowed = "<shadow x=1 y=-1 color=#00000080>",
        link     = "<color=#3d6b9c><ul>",
    },

    -- Icons (flipbook animations from icon_atlas)
    icon_atlas        = "ui_assets",
    icon_size         = 28,
    icon_gap          = 8,

    -- Vertical tabs
    vtab_w            = 140,   -- strip width when tab_position = left/right

    -- Textarea
    textarea_h             = 160,
    textarea_pad           = 10,
    textarea_border_w      = 2,
    textarea_bg            = "#f0f4ee",
    textarea_border        = "#b8ccb0",
    textarea_border_focus  = "#5b8c5a",
    textarea_text          = "#2d3b29",
    textarea_placeholder   = "#7a9471",
    textarea_caret         = "#2d3b29",

    -- Animation
    anim_press_scale   = 0.88,
    anim_release_scale = 1.08,
    anim_settle_scale  = 1.0,
    anim_press_dur     = 0.07,
    anim_bounce_dur    = 0.11,
    anim_settle_dur    = 0.09,

    -- Scroll wheel
    wheel_speed        = 80,   -- virtual-px per mouse-wheel tick
}
