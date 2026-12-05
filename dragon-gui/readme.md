# dragon-gui — Defold Runtime GUI Library

**Version 1.0.0** · A declarative, schema-driven GUI panel library for [Defold](https://defold.com).
You describe a panel as Lua tables (tabs, accordions, scrollviews, sliders, buttons, text areas…) and dragon-gui builds, lays out, animates and routes input for all the nodes at runtime. The only thing you need in the editor is **one root box node**.

---

## Table of contents

1. [Features](#1-features)
2. [Installation & file layout](#2-installation--file-layout)
3. [Quick start](#3-quick-start)
4. [Input bindings](#4-input-bindings)
5. [Constructor options](#5-constructor-options)
6. [Coordinates, sizing & layout rules](#6-coordinates-sizing--layout-rules)
7. [Common schema fields](#7-common-schema-fields)
8. [Widgets](#8-widgets)
   - [label](#label) · [button](#button) · [slider](#slider) · [checkbox](#checkbox) · [radio](#radio) · [buttongroup](#buttongroup) · [textarea](#textarea) · [scrollview](#scrollview) · [accordion](#accordion) · [tabview](#tabview)
9. [Layout containers: vstack / hstack](#9-layout-containers-vstack--hstack)
10. [Icons](#10-icons)
11. [Rich text & text options](#11-rich-text--text-options)
12. [Textures (atlas flipbooks)](#12-textures-atlas-flipbooks)
13. [Value API](#13-value-api)
14. [Visibility & reflow](#14-visibility--reflow)
15. [Dynamic tabs API](#15-dynamic-tabs-api)
16. [Textarea API](#16-textarea-api)
17. [Color API](#17-color-api)
18. [Header & header buttons](#18-header--header-buttons)
19. [Panel API (position, resize, destroy, debug)](#19-panel-api)
20. [Input handling & touch priority](#20-input-handling--touch-priority)
21. [Theme reference](#21-theme-reference)
22. [Callback cheat sheet](#22-callback-cheat-sheet)
23. [Full example](#23-full-example)
24. [Known limitations & gotchas](#24-known-limitations--gotchas)
25. [Troubleshooting](#25-troubleshooting)

---

## 1. Features

- Widgets: `label`, `button`, `slider`, `checkbox`, `radio`, `buttongroup`, `textarea`, `scrollview`, `accordion`, `tabview`
- Real text editing: blinking caret, tap-to-place, drag-select, double-tap word / triple-tap line, keyboard navigation, and a clipboard-ready method API (`insert`, `get_selection`, `copy`, `cut`, `paste`, …)
- Layout: `vstack`, `hstack`, automatic reflow when widgets are hidden/shown or resized
- Header bar with title, drag handle, close button and extra left/right buttons
- Icons (flipbook animations) on buttons, button-group items, tabs, accordion titles, header buttons
- Native Defold rich text (`<color>`, `<size>`, `<sprite>`, `<link>` …) through one pipeline, with named text styles
- Vertical/horizontal tab strips, tabs added and removed at runtime
- Value API (`get_value`, `set_value`, `get_values`, global `on_change`) for saving/restoring state
- Runtime colour API, header-button enable/disable
- Window-aware heights (scrollviews/tabviews can fill the real screen)
- Press/release animations, theme-driven styling, optional atlas textures everywhere

---

## 2. Installation & file layout

Copy the whole folder to **`dragon-gui/`** in your Defold project. All modules `require` each other as `dragon-gui.<module>`, so the folder name and location matter.

```
dragon-gui/
  dgui.lua            entry point (this is what you require)
  dgui_helpers.lua    colour / node / visibility helpers
  dgui_theme.lua      default theme
  dgui_anim.lua       press / tap / thumb animations
  dgui_reflow.lua     scrollview / stack / accordion reflow
  dgui_header.lua     header bar, close + extra buttons, dragging
  dgui_layouts.lua    vstack, hstack
  dgui_scrollview.lua scrollview
  dgui_accordion.lua  accordion
  dgui_tabview.lua    tabview (+ dynamic tabs)
  dgui_widgets.lua    label, button, slider, checkbox, radio, buttongroup
  dgui_textarea.lua   multi-line text editor (caret, selection, clipboard API)
  dgui_icon.lua       icon + text content helper
  dgui_text.lua       rich-text pipeline
  dgui_value_api.lua  get/set value, on_change
  dgui_color_api.lua  set_color / reset_color / header enable
  dgui_input.lua      on_input router
```

```lua
local dgui = require("dragon-gui.dgui")
```

### Editor setup (`.gui` file)

1. Add **one Box node** as the panel root. Any pivot works (dragon-gui compensates), size it to the panel size you want (e.g. 520 × 900), and note its id (e.g. `panel`).
2. Add a **font** named `default` (or set `theme.font` to your font's name).
3. If you use icons or textures, add your atlas to the GUI **Textures** list under the name `ui_assets` (or set `theme.icon_atlas`). See [Textures](#12-textures-atlas-flipbooks).

---

## 3. Quick start

```lua
local dgui = require("dragon-gui.dgui")

function init(self)
    msg.post(".", "acquire_input_focus")

    self.ui = dgui.new(self, "panel", {
        title    = "My Panel",
        position = dgui.POS.TOP_RIGHT,
        position_margin = 16,
    })

    self.ui:add({ type = "label",  text = "Hello!", x = 10, y = 10 })
    self.ui:add({
        type = "button", id = "go", text = "Go", x = 10, y = 50, w = 200,
        on_click = function(id) print("clicked", id) end,
    })
end

function on_input(self, action_id, action)
    return self.ui:on_input(action_id, action)   -- true = consumed
end

function on_message(self, message_id, message, sender)
    if self.ui:on_message(message_id, message, sender) then return end  -- <link> events
end

function final(self)
    self.ui:destroy()
    msg.post(".", "release_input_focus")
end
```

Call `ui:add()` as many times as you like; each call builds one widget tree.

---

## 4. Input bindings

Add these to your project's `.input_binding`:

| Action id | Trigger | Needed for |
|---|---|---|
| `touch` | Mouse button 1 **and/or** Touch 1 | everything |
| `scroll_up` / `scroll_down` | Mouse wheel up / down | wheel scrolling of scrollviews and textareas |
| `text` | Text trigger | editable textarea |
| `key_backspace` | `KEY_BACKSPACE` | editable textarea |
| `key_enter` | `KEY_ENTER` | editable textarea (new line) |
| `key_esc` | `KEY_ESC` | editable textarea (blur) |
| `key_delete` | `KEY_DELETE` | textarea: delete character after the caret *(optional)* |
| `key_left` `key_right` `key_up` `key_down` | arrow keys | textarea caret movement *(optional)* |
| `key_home` `key_end` | `KEY_HOME` / `KEY_END` | textarea: start / end of line *(optional)* |
| `key_shift` | `KEY_LSHIFT` **and** `KEY_RSHIFT` | textarea: Shift-select, Shift-click *(optional)* |

`ui:on_input()` returns `true` when dragon-gui consumed the event, so you can stop it reaching the game:

```lua
function on_input(self, action_id, action)
    if self.ui:on_input(action_id, action) then return true end
    -- game input here
end
```

---

## 5. Constructor options

```lua
local ui = dgui.new(self, root_node_id, options)
```

| Option | Type | Default | Description |
|---|---|---|---|
| `title` | string | none | Header title (rich text allowed). No title → no title node |
| `title_align` | `"left"`/`"center"`/`"right"` | `"left"` | Title alignment |
| `show_header` | bool | `true` | Build the header bar at all |
| `header_height` | number | `theme.header_h` (60) | Header height |
| `header_color` | colour | `theme.header_bg` | Header background |
| `header_text_color` | colour | `theme.header_text` | Title colour |
| `header_texture` | string | nil | Atlas animation for the header background |
| `draggable` | bool | `true` | Drag the panel by its header |
| `close_button` | bool | `true` | Show the "x" button (see [limitation](#24-known-limitations--gotchas)) |
| `close_button_size` | number | `max(32, header_h-16)` | Close button width |
| `close_button_color` | colour | `theme.danger` | Close button colour |
| `close_button_texture` | string | nil | Atlas animation; hides the "x" |
| `buttons` | table | `{}` | Extra header buttons — see [Header](#18-header--header-buttons) |
| `button_gap` | number | `4` | Gap between header buttons |
| `position` | `dgui.POS.*` | nil | Snap to a screen position at creation |
| `position_margin` | number | `0` | Margin from the screen edge when snapping |
| `title_rich`, `title_text_style`, `title_text_scale`, `title_leading`, … | | | Text options for the title ([Rich text](#11-rich-text--text-options)) |

The instance exposes its theme as `ui.theme`. Change it **before** `ui:add()`:

```lua
self.ui.theme.primary = "#3366ff"
```

---

## 6. Coordinates, sizing & layout rules

- **Schema space is top-left origin, Y grows down.** `x`/`y` are offsets from the top-left of the parent (root, scrollview content, tab panel, accordion section…). dragon-gui converts to Defold's Y-up space internally.
- `w`/`h` are in GUI units (the virtual canvas defined by your project, **not** window pixels).
- **Container-placed children** (inside `scrollview`, `accordion` sections, `tabview` panels, `vstack`, `hstack`) are positioned automatically: `x`/`y` on a child become *extra offsets* added to the automatic position. Usually leave them out.
- Each builder returns its size (`w`,`h`) so the parent knows how much space to give it. Stacking uses the returned height plus `gap`.
- `ui:add()` on the root uses `x`/`y` as absolute offsets from the panel's top-left.
- **Widget ids must be unique** across the whole panel, and become real GUI node ids (e.g. `id.."_bg"`, `id.."_lbl"`). Omit `id` and one is generated (`dgui_btn_3`), but you then can't address the widget.

### Height behaviour for scrollview and tabview

`h` can be:

| Value | Meaning |
|---|---|
| number | fixed height, clamped to the real window height minus header minus 20 |
| function | `h = function() return … end`, called on every refresh |
| omitted | fill window height − header − 100 |

`h_reserved = N` (instead of `h`) means "fill the **window** height minus header minus N". Heights are measured against the real window converted to virtual units, so panels fill taller screens. Minimum is 50 (scrollview) / `tab strip + 100` (tabview).

---

## 7. Common schema fields

| Field | Applies to | Description |
|---|---|---|
| `type` | all | Widget type string |
| `id` | all | Unique id (needed for the value/visibility/colour API) |
| `x`, `y` | all | Position offset |
| `w`, `h` | most | Size |
| `visible = false` | widgets with an `id` | Start hidden; siblings reflow around it |
| `font` | text widgets | Font name from the `.gui` file |
| `on_change(id, value)` | slider, checkbox, radio, buttongroup, textarea | Value changed |
| `rich`, `text_style`, `text_scale`, `leading`, `tracking`, `text_outline`, `text_shadow` | text widgets | [Text options](#11-rich-text--text-options) |

Colours accept `"#rrggbb"`, `"#rrggbbaa"`, `{r,g,b[,a]}` (0–1 floats) or a `vmath.vector4`.

---

## 8. Widgets

### label

```lua
{
    type = "label", id = "hp_lbl",
    text = "HP: <color=#e05555>42</color> / 100",
    x = 10, y = 10,
    w = 200,                 -- default 200
    h = 28,                  -- default 28 * text_scale
    color = "#7a9471",       -- default theme.text
    font = "default",
    wrap = false,            -- true: word-wrap inside w, height is measured
    text_style = "title",    -- see Rich text
}
```

- `wrap = true` with no `h` auto-measures the height; parents reflow when you `set_value` new text.
- Update: `ui:set_value("hp_lbl", "HP: 10")`.

### button

```lua
{
    type = "button", id = "save_btn",
    text = "Save", x = 10, y = 50,
    w = 160,                  -- default 160
    h = 56,                   -- default theme.btn_h
    color = "#5b8c5a",        -- default theme.primary
    text_color = "#ffffff",   -- default theme.primary_fg
    disabled = false,         -- build-time flag (greyed with theme.border)
    icon = "ic_save", icon_pos = "left", icon_size = 28, icon_color = "#ffffff",
    idle_texture = nil, pressed_texture = nil,   -- atlas animations
    on_click = function(id, schema) end,         -- fires on release over the button
}
```

- Icon only: `text = ""`.
- Change at runtime: `ui:set_value("save_btn", "Saved")`, `ui:set_icon("save_btn", "ic_done")` (nil removes), `ui:set_color("save_btn", "#ff0000")`.
- With `pressed_texture` set, the press animation/dimming is replaced by the texture swap.

### slider

```lua
{
    type = "slider", id = "volume",
    x = 10, y = 80,
    w = 280,                  -- track width (widget footprint is w + 50 for the readout)
    min = 0, max = 100, value = 80,
    step = 1,                 -- 0 = continuous
    show_value = true,        -- numeric readout right of the track (default true)
    label = "Volume",         -- optional label above the track
    thumb_size = nil,         -- thumb radius, default theme.slider_r (18)
    track_color = nil, fill_color = nil, thumb_color = nil,
    track_texture = nil, idle_texture = nil, pressed_texture = nil,
    on_change = function(id, value) end,
}
```

`get_value` → number. The readout shows `math.floor(value)`. Sliders have the highest touch priority (see [Input](#20-input-handling--touch-priority)).

### checkbox

```lua
{
    type = "checkbox", id = "loop_cb",
    label = "Loop forever", checked = true,
    size = 28,                -- default theme.check_size
    on_change = function(id, checked) end,
}
```

`get_value` → boolean. Tapping the label also toggles. The mark ("✓") is a fixed glyph and stays plain text.

### radio

```lua
{
    type = "radio", id = "direction",
    options = { "Left", "Right", "Up", "Down" },   -- strings (or any value; shown via tostring)
    value = "Right",          -- default: first option
    gap = 12, size = 28, dot_size = 14,
    on_change = function(id, value) end,
}
```

`get_value` → the selected option. Tapping a label also selects.

### buttongroup

Segmented selector. Horizontal rows wrap automatically; vertical = one button per row.

```lua
{
    type = "buttongroup", id = "mode", w = 380, h = 44,
    options = { "Low", "Medium", "High" },
    -- or tables:
    -- options = { "Easy", { value="hard", label="Hard", icon="ic_skull", icon_pos="left", texture="anim" } },
    value = "Medium",
    direction = "horizontal",     -- or "vertical" (full-width rows)
    align = "left",               -- vertical only: left-align content
    wrap = true,                  -- horizontal: wrap into rows (default true)
    flex = false,                 -- horizontal: equal widths filling each row
    btn_w = nil,                  -- force uniform button width
    btn_padding = 20, btn_gap = 2,
    char_width = 11,              -- px/char for width estimation
    stretch_last_row = true,      -- stretch buttons to fill row width (default true)
    icon = nil, icon_pos = "left", icon_size = 28, icon_gap = 8, icon_color = nil,
    idle_texture = nil, sel_texture = nil,
    option_textures = { High = "anim_name" },
    border_color = nil,
    on_change = function(id, value) end,
}
```

`get_value` → option value (for table options, the `value`, not the label).

### textarea

Multi-line text field with its own word-wrapping, a real caret, tap/click-to-place, selection and a clipboard-ready method API. Use it as an editor, a read-only log, or a selectable text view.

```lua
{
    type = "textarea", id = "notes", x = 10, y = 10, w = 400, h = 200,
    text = "",
    placeholder = "Notes…",
    editable   = false,       -- true: focus, type, caret, edit
    selectable = nil,         -- allow select/copy; default = editable
    multiline  = true,        -- false: single line, no wrap, Enter ignored, scrolls sideways
    max_length = nil,         -- codepoints (editable)
    line_height = nil,        -- override the line step (unscaled GUI units), see Troubleshooting
    auto_scroll = false,      -- stick to bottom on append_text (log view)
    drag_select = nil,        -- true: drag selects · false: drag scrolls
                              --   default: true on desktop, false on Android / iOS
    keep_focus_ids = { "copy_btn", "paste_btn" },  -- taps on these widgets do NOT blur the area
    clear_selection_on_blur = false,               -- default: selection stays when focus is lost
    rich = nil,               -- markup (read-only only) — see "Two modes" below
    padding = 10, border_width = 2, show_scrollbar = true,
    text_scale, leading, tracking,
    font, text_color, background_color, border_color, focus_border_color,
    selection_color = "#FF8A5C66", caret_color = nil, caret_width = 2,
    background_texture = nil,
    on_change = function(id, text) end,
    on_focus  = function(id) end,
    on_blur   = function(id) end,
    on_select = function(id, from, to, text) end,       -- from/to = nil when cleared
    on_cursor = function(id, index, line, col) end,
}
```

**Interaction**

| Gesture | Result |
|---|---|
| tap / click | places the caret on the exact character |
| drag (desktop, `drag_select`) | selects text |
| drag (touch devices) | scrolls; a tap (no drag) places the caret |
| double tap | selects the word (a run of letters/digits, spaces, or punctuation) |
| triple tap | selects the whole text line **including its newline** — Backspace then deletes the line |
| 4th tap | selects all |
| Shift + click, Shift + arrows | extends the selection |
| tap outside | blurs (selection is kept so toolbar buttons still work) |

Keyboard (when focused): typing, Backspace, Delete, Enter (new line), Left/Right/Up/Down (Up/Down keep the horizontal position), Home/End (visual line), Esc (blur). Navigation keys need the [optional bindings](#4-input-bindings).

**Two modes**

| Mode | When | Caret / selection | Layout |
|---|---|---|---|
| **custom** (default) | `editable`, or read-only with `rich = false` / `theme.rich_text = false` | yes | dragon-gui wraps the text itself and draws each visual line as its own text node |
| **rich** | read-only and `rich = true` (the theme default!) | no | the engine wraps and draws markup / inline sprites |

For a read-only area that must be selectable/copyable, set `rich = false`. In custom mode, `<size>` / `<link>` markup is not applied — use `text_scale`. The `ui:textarea_*` methods are no-ops (return `""`/`nil`) on rich areas.

**Details**

- Cursor positions are **codepoint indices**: `0` = before the first character, `#text` = after the last.
- Caret, selection and text share one line-step formula, so they cannot drift apart. The step comes from the engine's real layout when available, else font metrics, else `line_height`.
- A caret at a soft-wrap boundary is drawn at the start of the next line unless you clicked at the end of the previous one.
- The theme supplies `textarea_selection` and `textarea_caret` (both optional, see [Theme](#21-theme-reference)).
- Needs the [text/key bindings](#4-input-bindings). A read-only area that fits its box doesn't swallow touches, so a parent scrollview can scroll over it.
- Programmatic access: [Textarea API](#16-textarea-api).

### scrollview

Vertical scrolling container with stencil clipping; children stack top to bottom.

```lua
{
    type = "scrollview", id = "sv", x = 0, y = 80,
    w = 400,
    h = 500,                  -- or h_reserved = 0 / h = function
    padding = 8,              -- default 8
    gap = 8,
    bottom_padding = 8,       -- extra space after last child
    show_scrollbar = true,    -- visual only
    background_color = "#e8efe4", background_texture = nil,
    children = { { type = "label", text = "Item 1" }, … },
}
```

`get_value` → scroll offset (px). `set_value("sv", 100)` scrolls. Drag to scroll (natural direction), mouse wheel also works. The scrollbar is an indicator, not draggable.

### accordion

```lua
{
    type = "accordion", id = "settings", x = 0, y = 0, w = 380,   -- default w 300
    gap = 4,
    bar_idle_texture = nil, bar_open_texture = nil, content_texture = nil,
    title_text_style = nil, title_rich = nil, …,                  -- accordion-wide title text options
    on_section_change = function(section_id) end,                 -- a section opened
    on_toggle = function(section_id, is_open) end,
    sections = {
        {
            id = "audio", title = "Audio", open = false,
            icon = "ic_sound", icon_pos = "left", icon_size = 28, icon_color = nil,
            title_color = nil, content_color = nil, content_texture = nil,
            bar_idle_texture = nil, bar_open_texture = nil,
            padding = 10, child_gap = 10,
            -- per-section text options override the accordion-wide ones:
            -- rich, text_style, text_scale, leading, tracking, …
            children = { { type = "slider", id = "vol", w = 300 } },
        },
    },
}
```

- Tapping a bar opens that section and **closes the others** (single-open). Tapping the open one closes it.
- `get_value` → open section id or `nil`. `set_value("settings","audio")` opens; `set_value("settings", nil)` closes all.
- Section height follows its children; hidden children are skipped. Parent scrollviews/stacks reflow when sections toggle.
- Bar arrow glyphs (`>` / `v`) are fixed.

### tabview

```lua
{
    type = "tabview", id = "tabs", x = 0, y = 60, w = 520,
    h = 800,                       -- or h_reserved = 0
    tab_position = "top",          -- "top" | "left" | "right"
    tab_height = 60,               -- top: strip height · vertical: height of EACH tab (default theme.tab_h)
    tab_width = 140,               -- vertical: strip width (default theme.vtab_w)
    tab_align = "left",            -- vertical label alignment ("left"/"center")
    tab_min_w = 80, tab_max_w = 140, tab_padding = 14,   -- top strip auto-width
    tab_flex = false,              -- equal-width tabs filling the strip
    tab_icon_pos = nil, tab_icon_tint = true,
    tab_idle_texture = nil, tab_active_texture = nil,
    tab_strip_color = nil, tab_strip_texture = nil,
    panel_padding = 12, panel_gap = 12,
    panel_background_color = nil, panel_background_texture = nil,
    tab_rich, tab_text_style, tab_text_scale, …,           -- text options for all tab labels
    on_tab_change = function(tab_id) end,
    tabs = {
        { id = "general", label = "General", icon = "ic_gear" },
        { id = "log", label = "Log", width = 120, idle_texture = nil, active_texture = nil,
          icon_pos = "top", icon_size = 28, icon_tint = true,
          text_style = "accent" },   -- per-tab text options
    },
    panels = {
        general = { { type = "label", text = "General" }, … },
        log     = { … },
    },
}
```

- The first tab starts active. `panels[tab.id]` (or `tab.children`) holds each tab's children, laid out top-to-bottom with `panel_padding` / `panel_gap`.
- Tab ids are generated (`tab_1`…) when omitted.
- `get_value` → active tab id; `set_value("tabs","log")` switches.
- Strips that overflow scroll by dragging (vertical strips drag vertically) and auto-reveal the selected tab.
- Tab icons are tinted with the tab text colour unless `icon_tint = false` (per tab) / `tab_icon_tint = false` (per tabview).
- Disabled panels are hidden, and input to hidden panels is ignored (ancestor-aware visibility check).
- Add/remove tabs at runtime: [Dynamic tabs API](#15-dynamic-tabs-api).

---

## 9. Layout containers: vstack / hstack

Position children without specifying coordinates. Both support background colour/texture.

```lua
{
    type = "vstack", id = "form", x = 10, y = 60,
    gap = 12,                         -- default 8
    padding = 0, padding_x = nil, padding_y = nil,
    w = nil, h = nil,                 -- vstack: w default = widest child + padding; h = content
    background_color = nil, background_texture = nil,
    children = {
        { type = "label",  text = "Name" },
        { type = "button", id = "ok_btn", text = "OK" },
    },
}

{
    type = "hstack", x = 10, y = 60, gap = 8,
    children = {
        { type = "button", id = "yes", text = "Yes", w = 100 },
        { type = "button", id = "no",  text = "No",  w = 100 },
    },
}
```

Hidden children (`set_visible(id,false)` or `visible=false`) collapse out of the flow and the stack re-measures itself; nested containers reflow up the chain (up to 8 levels).

---

## 10. Icons

An icon is a **flipbook animation name** in the atlas given by `theme.icon_atlas` (default `"ui_assets"`, which must exist in the `.gui` Textures list).

| Key | Meaning |
|---|---|
| `icon` | Flipbook name; omit for text only |
| `icon_pos` | `"left"` (default) · `"right"` · `"top"` |
| `icon_size` | default `theme.icon_size` (28) |
| `icon_color` | tint (default white = untinted) |
| `text = ""` | icon only |

Supported on: `button`, `buttongroup` (per option), `tabview` tabs, `accordion` sections, header buttons.
Not supported on: `label`, `checkbox`, `radio` rows.

```lua
{ type = "button", text = "Save", icon = "ic_save" }
{ type = "button", text = "", icon = "ic_gear", w = 56 }                   -- icon only
{ type = "accordion", sections = { { title = "Audio", icon = "ic_sound" } } }
buttons = { { id = "apply", label = "Apply", icon = "ic_check" } }          -- header
ui:set_icon("save_btn", "ic_done")      -- change at runtime (nil removes). Buttons only.
ui:set_tab_icon("tabs", "log", "ic_warn")
```

Theme: `icon_atlas`, `icon_size`, `icon_gap`, `tab_icon_size`.

---

## 11. Rich text & text options

Every text node goes through one pipeline (`dgui_text.lua`): labels, buttons, buttongroup items, tabs, accordion titles, header title/buttons, checkbox/radio/slider labels, textarea (text + placeholder).

### Engine requirement

Defold's native rich text (`<color>`, `<size>`, `<sprite>`, `<link>` …) and `gui.get_layout_objects()` ship in the **1.14.2 alpha** API; stable is 1.14.0 / beta 1.14.1 at the time the library was written. There is no enable flag. dragon-gui detects support via `gui.get_layout_objects ~= nil`:

- supported → markup works everywhere
- not supported → markup is **stripped**, users see clean text, never literal tags
- override: `dgui.set_rich_support(true | false | nil)` (nil = auto)

### Options

| Option | Effect |
|---|---|
| `rich` | `true`: markup allowed. `false`: shown literally (`<`, `&` escaped). Default `theme.rich_text` (**true**) |
| `text_style` | preset name from `theme.text_styles`, or raw opening tags `"<size=130%><color=#fff>"` (closing tags auto-generated) |
| `text_scale` | uniform text scale (also grows label height / button-group widths / tab widths) |
| `leading`, `tracking` | line spacing / letter spacing |
| `text_outline`, `text_shadow` | node outline / shadow colour (font must support them) |

Prefixed variants for compound widgets:

- tabview: `tab_rich`, `tab_text_style`, `tab_text_scale`, … (per tab: plain keys)
- accordion: `title_rich`, `title_text_style`, … (per section: plain keys)
- header: `title_rich`, `title_text_style`, `title_text_scale`, … (header buttons take plain keys)

```lua
{ type = "label", text = "HP: <color=#e05555>42</color> / 100", text_style = "title" }
{ type = "label", text = "Wrapped paragraph with <ul>underline</ul> …", w = 320, wrap = true }
{ type = "label", text = user_name, rich = false }                -- untrusted text stays literal
{ type = "button", text = "Buy <sprite animation=coin width=1em/> 50", text_scale = 1.2 }
ui.theme.text_styles.warn = "<color=#ffaa00><outline size=1 color=#000000>"
```

Available markup: `color`, `size`, `outline`, `shadow`, `gradient`, `ul`, `strike`, `shake`, `wave`, `link`, `sprite`. There is **no bold/italic** tag — use a different `font`.

### Named styles

`theme.text_styles` ships with: `title, subtitle, small, big, muted, accent, danger, success, outlined, shadowed, link`. The table is copied per instance, so edit it freely.

### Escaping untrusted text

```lua
local TX = require("dragon-gui.dgui_text")
ui:set_value("chat_lbl", TX.escape(player_message))
```

`theme.rich_text` defaults to `true`, so any string containing `<` or `&` is parsed as markup on a supporting engine. Set `ui.theme.rich_text = false` to restore literal text globally, or `rich = false` per widget. Editable textareas always show text literally.

### Inline sprites

`<sprite animation=coin width=1em height=1em/>` only *reserves space* in Defold. dragon-gui then puts a real box node + flipbook into each reserved slot using `gui.get_layout_objects()`. Atlas: `atlas=` attribute or `theme.icon_atlas`. If sprites look vertically mirrored, flip `TX.SPRITE_Y_UP` in `dgui_text.lua`.

### Links

`<link id=shop src=buy>Shop</link>` produces `text_object_clicked/hovered/unhovered` messages to your GUI script:

```lua
function on_message(self, message_id, message, sender)
    if self.ui:on_message(message_id, message, sender) then return end
end

self.ui:on_link(function(event, link_id, src, msg)
    if event == "clicked" then print("link", link_id, src) end   -- "clicked" | "hovered" | "unhovered"
end)
```

### Unverified on a real engine

The rich-text code was exercised against a mock of the `gui` API. Not confirmed on a 1.14.2 build: (a) whether `gui.get_text_metrics_from_node` measures markup-aware text (used to centre icon+text and measure wrapped labels), (b) whether layout objects are available immediately after `gui.set_text` in the same frame, (c) the sign convention of `y` in layout objects (`SPRITE_Y_UP`).

---

## 12. Textures (atlas flipbooks)

Many widgets take optional texture fields (`idle_texture`, `pressed_texture`, `sel_texture`, `bar_idle_texture`, `tab_active_texture`, `background_texture`, `content_texture`, `header_texture`, `close_button_texture`, …). Each is a **flipbook animation name** played on a box node.

Important: the node's texture is always set to the GUI texture named **`ui_assets`** (icons use `theme.icon_atlas`). So:

1. Add your atlas to the `.gui` Textures list with the name `ui_assets`.
2. Give each frame/animation a name and pass that name.

If the atlas isn't in the GUI textures, the calls fail/are ignored and the node renders as a plain coloured box.

---

## 13. Value API

```lua
ui:get_value(id)          -- one widget's logical value
ui:get_values()           -- { [id] = value } for every widget that has one
ui:set_value(id, value)   -- update visuals + fire callbacks
ui:on_change(fn)          -- global hook; pass nil to remove
```

| Widget | `get_value` returns | `set_value` accepts |
|---|---|---|
| slider | number | number (clamped, stepped) |
| checkbox | boolean | boolean |
| radio | selected option | option |
| buttongroup | selected value | value |
| tabview | active tab id | tab id |
| accordion | open section id / nil | section id or nil |
| scrollview | scroll offset (px) | number |
| textarea | text | string |
| label | — | string (sets text) |
| button | — | string (sets text) |

`set_value` fires the widget's own `on_change` **and** the global hook (the textarea fires both once). `get_value` returns `nil` (and prints a warning) for unknown ids; `get_values` omits widgets without a value (labels, buttons).

### Global hook

```lua
ui:on_change(function(id, widget_type, value)
    if id == "vol_sld" then
        ui:set_value("vol_lbl", "Volume: " .. math.floor(value))
    end
end)
```

It also fires for user interaction, tab switches, accordion toggles, scrollview scrolling and textarea typing. Register it **before** `add()` if you want it to fire during state restoration.

### Save / restore state

```lua
sys.save(sys.get_save_file("mygame", "ui"), ui:get_values())

local saved = sys.load(sys.get_save_file("mygame", "ui"))
for id, v in pairs(saved) do ui:set_value(id, v) end
```

### Legacy shims

```lua
ui:get(id)                 -- raw internal state table (treat as read-only)
ui:set(id, { text = "x", value = 5, color = "#ff0000", enabled = false })
```

---

## 14. Visibility & reflow

```lua
ui:set_visible("vol_sld", false)
```

Hides/shows a widget and reflows its parent chain (scrollview, vstack, hstack, accordion section) so siblings fill the gap. Hidden widgets don't receive input — the check walks all ancestors, so widgets on inactive tab panels or collapsed accordion sections are never "ghost-clickable".

`visible = false` in the schema starts a widget hidden (requires an `id`); dragon-gui runs a reflow pass after `add()`.

```lua
{ type = "buttongroup", id = "trigger", options = { "Tap", "Touch", "Hold" }, value = "Tap",
  on_change = function(_, v)
      ui:set_visible("vol_sld", v == "Touch")
  end },
{ type = "slider", id = "vol_sld", min = 0, max = 100, visible = false },
```

Stacks, scrollviews and accordion sections reflow; **tab panels** do not collapse hidden children (tab panels are positioned by cursor at build time).

---

## 15. Dynamic tabs API

```lua
ui:add_tab("tabs", { id = "log", label = "Log (0)", icon = "ic_log", select = true, index = 2 },
           { { type = "textarea", id = "log_ta", h = 200 } })   -- children optional
ui:add_to_tab("tabs", "log", { type = "button", text = "Clear" })
ui:set_tab_label("tabs", "log", "Log (3)")
ui:set_tab_icon("tabs", "log", "ic_warn")      -- nil removes
ui:select_tab("tabs", "log")
ui:remove_tab("tabs", "log")                    -- deletes panel + unregisters its widgets
ui:get_tabs("tabs")                             -- ordered list of ids
```

- `add_tab` returns the tab id (or nil on a duplicate id). Omit `id` to auto-generate. `def` also accepts `width`/`height`, `icon_pos`, `icon_size`, `idle_texture`, `active_texture`, `children`.
- The first tab added to an empty tabview becomes active silently.
- Removing the active tab selects its neighbour.
- Widgets inside a removed tab are deleted and unregistered; their ids become free again.

---

## 16. Textarea API

### Value API (same as every widget)

```lua
ui:get_value("notes")                 -- text
ui:set_value("notes", "hi")           -- replace all text (caret goes to the end)
ui:append_text("log", "line\n")       -- append at the END; honours auto_scroll
ui:focus_textarea("notes")
ui:blur_textarea()
```

### Cursor, selection & clipboard methods

Call them as `ui:textarea_<name>(id, ...)`. They work whether or not the area is focused, so they can be wired straight to GUI buttons. Methods that **change** text (`insert`, `delete_*`, `cut`, `paste`) only work on `editable` areas; reading and selecting methods work on any custom-mode area (see [Two modes](#textarea)).

> `ui:textarea_*` and `ui:set_clipboard` are defined in `dgui.lua`. If they are missing, you are running an older `dgui.lua` — it needs the wrapper block that loops over `TA.PUBLIC`.

| Method | Returns | Description |
|---|---|---|
| `insert(id, text)` | `true` if text changed | Insert at the caret, replacing any selection. Respects `max_length`; newlines become spaces when `multiline = false` |
| `get_selection(id)` | string | Selected text (`""` if none) |
| `has_selection(id)` | boolean | Is anything selected? |
| `get_selection_range(id)` | `from, to` or `nil` | Selection as cursor positions |
| `get_cursor(id)` | `index, line, col` | Caret position; `line`/`col` are 1-based text lines |
| `set_cursor(id, index)` | — | Move the caret (clears selection) |
| `set_selection(id, from, to)` | — | Select between two positions (`to` becomes the caret) |
| `clear_selection(id)` | — | Deselect, keep the caret |
| `select_all(id)` | — | Select everything |
| `select_word(id [,index])` | — | Select the word at `index` (default: caret) |
| `select_line(id [,line])` | — | Select a whole text line incl. its newline (default: caret's line) |
| `get_line(id [,line])` | string | Text of a line **without** its newline (default: caret's line) |
| `get_line_count(id)` | number | Number of text lines (split on `\n`, not wrapped lines) |
| `delete_selection(id)` | removed text | Delete the selection |
| `delete_line(id [,line])` | removed text | Delete a whole line (default: caret's line) |
| `copy(id [,all])` | copied text | Copy the selection to the clipboard; with `all = true` and nothing selected, copy the whole text |
| `cut(id)` | cut text | Copy the selection, then delete it |
| `paste(id [,text])` | `true` if changed | Insert the clipboard (or `text`, if given) at the caret |
| `recalibrate(id)` | `line_h, source` | Re-read the line step from the engine (after changing font/scale) |

`line` arguments are 1-based text lines (paragraphs). Positions are codepoint indices.

### Hooking methods to buttons

Taps on the widgets in `keep_focus_ids` don't blur the textarea, so the keyboard and caret stay put:

```lua
self.ui:add({
    type = "textarea", id = "notes", w = 500, h = 260, editable = true,
    keep_focus_ids = { "copy_btn", "cut_btn", "paste_btn", "sel_btn" },
    on_select = function(id, from, to, text)
        local has = (from ~= nil)
        -- e.g. grey out Copy/Cut while nothing is selected
    end,
})

self.ui:add({ type = "hstack", gap = 8, children = {
    { type = "button", id = "copy_btn",  text = "Copy",  w = 110,
      on_click = function() self.ui:textarea_copy("notes", true) end },     -- selection, else all
    { type = "button", id = "cut_btn",   text = "Cut",   w = 110,
      on_click = function() self.ui:textarea_cut("notes") end },
    { type = "button", id = "paste_btn", text = "Paste", w = 110,
      on_click = function() self.ui:textarea_paste("notes") end },
    { type = "button", id = "sel_btn",   text = "Select all", w = 150,
      on_click = function() self.ui:textarea_select_all("notes") end },
}})
```

More recipes:

```lua
-- append at the caret (not at the end)
self.ui:textarea_insert("notes", "Hello ")

-- insert a snippet, e.g. from an emoji / template button
self.ui:textarea_insert("notes", "\n— " .. speaker .. ": ")

-- read the current line, or the whole selection
local line = self.ui:textarea_get_line("notes")
local sel  = self.ui:textarea_get_selection("notes")

-- where am I?
local index, line_no, col = self.ui:textarea_get_cursor("notes")

-- select line 3 and delete it
self.ui:textarea_select_line("notes", 3)
self.ui:textarea_delete_line("notes", 3)

-- select a range, jump to the start
self.ui:textarea_set_selection("notes", 0, 5)
self.ui:textarea_set_cursor("notes", 0)
```

### Clipboard provider

By default `copy`/`cut`/`paste` use an **in-memory clipboard**, so copy and paste inside your game work with no extension. When you add a native clipboard extension, plug it in once:

```lua
self.ui:set_clipboard({
    set = function(text) clipboard.copy(text) end,       -- called on copy / cut
    get = function() return clipboard.paste() end,       -- called on paste
})
```

(`copy`/`paste` are accepted as alternative key names. The function names above belong to your extension — use whatever it exposes.) The in-memory copy is always kept as a fallback if `get` fails or returns a non-string. Pass `nil` to go back to memory only.

### Programmatic notes

- `set_value` / `set_text` fires `on_change` and the global hook once, moves the caret to the end, and clears the selection.
- `append_text` keeps the caret at the end only if it was already there.
- `on_cursor` / `on_select` fire only when the caret or selection actually changed.
- All methods print a warning and return `nil` if the id is not a textarea.
- Enable debug output with `require("dragon-gui.dgui_textarea").DEBUG = true`: it prints the line step (and where it came from) and, for each tap, the clip coordinates → line → position.

---

## 17. Color API

```lua
ui:set_color(id, color)     -- tint a widget (or header parts)
ui:reset_color(id)          -- restore; id = nil resets everything
```

| id | Effect |
|---|---|
| `"header"` | header bar + close + extra buttons |
| `"close"` (or `"dgui_header_close"`) | close button only |
| a header button id | that header button |
| widget id | `button` (background), `slider` (fill + thumb), `checkbox` (box when checked), `radio` (selected ring/dot), `buttongroup` (selected button), `accordion` (open bars) |

Other widget types print `unsupported widget type`. Custom colours survive later interaction (selection changes keep using the custom colour).

---

## 18. Header & header buttons

The header is built by `dgui.new` unless `show_header = false`.

```lua
self.ui = dgui.new(self, "panel", {
    title = "Settings",
    buttons = {
        { id = "apply", label = "Apply", icon = "ic_check", side = "left",
          color = "#5b8c5a", label_color = "#ffffff", flex = 1, margin_h = 4,
          texture = nil,
          on_click = function(id) end },
        { id = "help", label = "?", color = "#4a7c90", on_click = function(id) end },
    },
})
```

| Button field | Description |
|---|---|
| `id` | passed to `on_click`; used by the colour/enable API |
| `label` | text (rich allowed; plain text-option keys like `text_style` apply) |
| `side` | `"left"` or anything else/omitted = right |
| `color`, `label_color` | background / text colour |
| `flex` | relative width weight (default 1) |
| `margin_h` | vertical shrink inside the bar (default 4) |
| `icon`, `icon_pos`, `icon_size`, `icon_color` | icon (default size 24) |
| `texture` | atlas animation; replaces label/icon |
| `on_click(id)` | fires on release over the button |

Right-side buttons sit to the left of the close button. When there is no `title`, left and right zones share the bar width.

Runtime:

```lua
ui:set_header_title("Advanced")
ui:set_header_visible(false)
ui:set_header_enabled("apply", false)     -- disable one button
ui:set_header_buttons_enabled(false)      -- all, including close
ui:is_header_button_enabled("apply")      -- bool
```

`set_header_enabled(false)` dims the colour to 40% **and** disables the node (`gui.set_enabled(node,false)`), which also stops input; enabling restores the original colour.

### Dragging

`draggable` (default true) lets the user drag the panel by the header; the panel is clamped to the screen.

### Close button — read this

`dgui_header.lua` builds the red "x" button, but in the supplied source **nothing handles taps on it and `options.on_close` is never read** (the older README advertised `on_close`; it isn't wired in these files). Workaround: hide the built-in one and use a header button:

```lua
dgui.new(self, "panel", {
    title = "Panel",
    close_button = false,
    buttons = { { id = "close", label = "x", color = "#e05555",
                  on_click = function() gui.set_enabled(gui.get_node("panel"), false) end } },
})
```

Or add a close-tap branch to `Header.on_input` (check `hdr.close_btn` with `gui.pick_node`, same pattern as the extra buttons).

---

## 19. Panel API

```lua
ui:set_position(dgui.POS.CENTER, 12)
```

`dgui.POS`: `TOP_LEFT TOP_CENTER TOP_RIGHT · MID_LEFT CENTER MID_RIGHT · BOT_LEFT BOT_CENTER BOT_RIGHT`. Positions use the virtual canvas size. Also settable at creation via `position` / `position_margin`.

```lua
ui:available_h(reserved)   -- canvas height minus header minus reserved (min 50)
ui:available_w()           -- root node width
ui:refresh_layout()        -- re-measure window; resizes h_reserved/h-resolver scrollviews & tabviews
ui:destroy()               -- delete all nodes (call in final())
ui:debug_scrollviews()     -- print scrollview diagnostics
```

### Window resize

dragon-gui does **not** register a window listener itself. Call `refresh_layout()` when the window changes:

```lua
window.set_listener(function(self, event, data)
    if event == window.WINDOW_EVENT_RESIZED then
        self.ui:refresh_layout()
    end
end)
```

(Call it from wherever you already receive resize events if `window.set_listener` is used elsewhere in the project.) It re-reads `gui.get_width/height` and `window.get_size`, which also keeps touch coordinate scaling correct.

---

## 20. Input handling & touch priority

`ui:on_input(action_id, action)` routes in this order:

1. **Text/key actions** (anything not touch/scroll) → focused textarea.
2. **Mouse wheel** (`scroll_up` / `scroll_down`) → topmost textarea under the pointer that can scroll, else topmost scrollview.
3. **Header** (extra buttons, then dragging).
4. **Tab strips** (tap to select, drag to scroll the strip).
5. **Textareas** (tap = caret, multi-tap selection, drag-select or drag-scroll, blur on outside tap unless the tap hits a `keep_focus_ids` widget).
6. **Sliders** — highest content priority: once a press hits a slider track/thumb it owns the touch until release; scrollview candidates are discarded.
7. **Scrollviews** — arm on press; if the pointer moves more than 10 virtual px vertically, the scrollview takes over and blocks buttons etc.
8. **Buttongroups → checkboxes → radios → buttons → accordion bars.**
9. Fallback scrollview drag handling.

Coordinates: raw window pixels (`action.x/y`) go to `gui.pick_node`; they are scaled to virtual GUI units for all distance math (so dragging works with stretched windows).

Because widget actions fire on **release**, a drag that turns into a scroll doesn't trigger button clicks.

---

## 21. Theme reference

`ui.theme` is a copy of `dgui_theme.lua` (nested tables copied per instance). Defaults (light/sage):

| Group | Keys (default) |
|---|---|
| Base | `bg #f0f4ee`, `surface #e8efe4`, `surface2 #dde8d8`, `border #b8ccb0`, `divider #c8d8c0`, `primary #5b8c5a`, `primary_dark #3d6b3c`, `primary_fg #ffffff`, `accent #f4a261`, `danger #e05555`, `success #3da86a`, `text #2d3b29`, `text_muted #7a9471`, `text_on_primary #ffffff`, `font "default"` |
| Button | `btn_h 56` |
| Slider | `slider_h 10`, `slider_r 18` (thumb radius), `slider_track #c8d8c0`, `slider_fill #5b8c5a`, optional `slider_idle_texture` |
| Header | `header_h 60`, `header_bg #dde8d8`, `header_text #2d3b29`, `header_border #b8ccb0` |
| Scrollbar | `scrollbar_w 6`, `scrollbar_bg #c8d8c0`, `scrollbar_fg #5b8c5a` |
| Tabs | `tab_h 60`, `tab_bg #dde8d8`, `tab_bg_active #f0f4ee`, `tab_indicator #5b8c5a`, `tab_indicator_h 3`, `tab_text #7a9471`, `tab_text_active #2d3b29`, `tab_icon_size 28`, `vtab_w 140` |
| Accordion | `accordion_h 52`, `accordion_bg #e8efe4`, `accordion_bg_open #dde8d8`, `accordion_text #2d3b29`, `accordion_border #b8ccb0` |
| Button group | `btngroup_h 48`, `btngroup_sel #5b8c5a`, `btngroup_sel_fg #ffffff`, `btngroup_idle #e8efe4`, `btngroup_idle_fg #5b8c5a`, `btngroup_border #b8ccb0`, optional `btngroup_idle_texture` |
| Checkbox / radio | `check_size 28`, `check_bg #e8efe4`, `check_bg_on #5b8c5a`, `check_border #b8ccb0`, `check_mark #ffffff`, `radio_size 28`, `radio_dot_size 14` |
| Rich text | `rich_text true`, `text_scale 1`, `text_styles { … }` |
| Icons | `icon_atlas "ui_assets"`, `icon_size 28`, `icon_gap 8` |
| Textarea | `textarea_h 160`, `textarea_pad 10`, `textarea_border_w 2`, `textarea_bg #f0f4ee`, `textarea_border #b8ccb0`, `textarea_border_focus #5b8c5a`, `textarea_text #2d3b29`, `textarea_placeholder #7a9471`, optional `textarea_selection` (default `#FF8A5C66`), `textarea_caret` (default: text colour) |
| Animation | `anim_press_scale 0.88`, `anim_release_scale 1.08`, `anim_press_dur 0.07`, `anim_bounce_dur 0.11`, `anim_settle_dur 0.09` |
| Mouse wheel | `wheel_speed 80` |

Dark theme example:

```lua
local t = self.ui.theme
t.surface, t.surface2, t.text = "#23272e", "#2b3038", "#e6e9ef"
t.primary, t.tab_bg, t.tab_bg_active = "#4c8dff", "#1b1e24", "#23272e"
t.textarea_bg, t.textarea_text = "#1b1e24", "#e6e9ef"
```

Some colours are baked into a few places at build time, so apply theme changes **before** `add()`.

---

## 22. Callback cheat sheet

| Where | Signature |
|---|---|
| button `on_click` | `(id, schema)` |
| header button `on_click` | `(id)` |
| slider / checkbox / radio / buttongroup `on_change` | `(id, value)` |
| textarea `on_change` | `(id, text)` · `on_focus(id)` · `on_blur(id)` · `on_select(id, from, to, text)` · `on_cursor(id, index, line, col)` |
| tabview `on_tab_change` | `(tab_id)` |
| accordion `on_section_change` | `(section_id)` (section opened) |
| accordion `on_toggle` | `(section_id, is_open)` |
| `ui:on_change(fn)` | `(id, widget_type, value)` |
| `ui:on_link(fn)` | `(event, link_id, src, message)` |

Note: `ui:set_value("accordion", …)` calls `on_toggle` for **every** section with its new state.

---

## 23. Full example

```lua
local dgui = require("dragon-gui.dgui")

function init(self)
    msg.post(".", "acquire_input_focus")

    self.ui = dgui.new(self, "panel", {
        title = "<size=110%>BEHAVIORS</size>",
        header_height = 56,
        position = dgui.POS.TOP_RIGHT, position_margin = 16,
        close_button = false,
        buttons = {
            { id = "reset", label = "Reset", side = "left", color = "#e05555",
              on_click = function() self.ui:set_value("vol_sld", 80) end },
            { id = "hide", label = "x", color = "#7a9471",
              on_click = function() gui.set_enabled(gui.get_node("panel"), false) end },
        },
    })

    local t = self.ui.theme
    t.primary = "#4a7c59"

    self.ui:on_change(function(id, wtype, val)
        if id == "vol_sld" then
            self.ui:set_value("vol_lbl", "Volume: " .. math.floor(val))
        end
    end)

    self.ui:add({
        type = "tabview", id = "tabs", x = 0, y = 56, w = 520, h_reserved = 0,
        tab_height = 64,
        on_tab_change = function(tab) print("tab:", tab) end,
        tabs = {
            { id = "audio",    label = "AUDIO"    },
            { id = "graphics", label = "GRAPHICS" },
            { id = "log",      label = "LOG"      },
        },
        panels = {
            audio = {
                { type = "scrollview", id = "audio_sv", w = 496, h_reserved = 130,
                  children = {
                    { type = "label", id = "vol_lbl", text = "Volume: 80", h = 26 },
                    { type = "slider", id = "vol_sld", w = 360, min = 0, max = 100,
                      value = 80, step = 1, show_value = false },
                    { type = "buttongroup", id = "trigger", w = 360,
                      options = { "Tap", "Touch", "Hold" }, value = "Tap" },
                    { type = "checkbox", id = "haptic", label = "Haptic feedback", checked = true },
                  } },
            },
            graphics = {
                { type = "accordion", id = "gfx", w = 480, gap = 0,
                  sections = {
                    { id = "quality", title = "Quality", open = true,
                      children = {
                        { type = "buttongroup", id = "gfx_q", w = 360,
                          options = { "Low", "Medium", "High" }, value = "High" } } },
                    { id = "shadows", title = "Shadows",
                      children = {
                        { type = "slider", id = "shadow", w = 320, min = 0, max = 100, value = 50 } } },
                  } },
            },
            log = {
                { type = "textarea", id = "log_ta", w = 496, h = 300,
                  auto_scroll = true, text = "Ready.\n" },
            },
        },
    })

    self.ui:append_text("log_ta", "Panel built.\n")
end

function on_input(self, action_id, action)
    return self.ui:on_input(action_id, action)
end

function on_message(self, message_id, message, sender)
    if self.ui:on_message(message_id, message, sender) then return end
    if message_id == hash("save") then
        sys.save(sys.get_save_file("mygame", "ui"), self.ui:get_values())
    end
end

function final(self)
    self.ui:destroy()
    msg.post(".", "release_input_focus")
end
```

---

## 24. Known limitations & gotchas

- **Header close button does nothing** and `on_close` is not read (see [workaround](#close-button--read-this)).
- `toggle`, `dropdown` and `text_input` appear in the value API's type list but **have no builders** — they can't be created.
- Widgets can only be appended at runtime to **tab panels** (`add_to_tab`). Scrollviews, accordions and stacks are built once; show/hide with `set_visible` instead. Runtime accordion sections aren't supported.
- Accordions enforce single-open on tap, but the builder doesn't stop you declaring several `open = true`.
- The scrollview scrollbar is not draggable.
- Button `disabled` is a build-time flag (greyed colour). To toggle at runtime you can set `ui:get(id).disabled`, but the colour won't change — use `ui:set_color`.
- Editable textareas always show literal text. Rich (markup) read-only textareas have no caret or selection — set `rich = false` to make a read-only area selectable.
- Textarea limits: no undo/redo, no Ctrl+C/V shortcuts (use the `copy`/`cut`/`paste` methods), IME composition text (`marked_text`) is consumed but not drawn until committed, and `<size>`/`<link>` markup is ignored in custom mode.
- Closable tabs, icons on label/checkbox/radio rows, and a draggable scrollbar are not implemented.
- Text-width estimates (button groups, tab widths, checkbox label width) use per-character constants (`char_width 11`, ~10 for tabs, 9 for checkbox labels). Tune `char_width`, `btn_w`, `tab_min_w/max_w` or use `flex`/`tab_flex` for exact layouts.
- Widget ids become real GUI node ids — duplicates will collide.
- `ui:destroy()` deletes the nodes dragon-gui created; it does not delete your root node.
- Slider footprint is `w + 50` (space for the readout) even with `show_value = false`; account for it in layouts.
- `refresh_layout()` must be called by you on resize (see [Window resize](#window-resize)).

---

## 25. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| Nothing appears | Root node id wrong, or `dgui.new` called before the GUI is ready; check the root id in the `.gui` file |
| `module 'dragon-gui.dgui_helpers' not found` | Folder isn't at `dragon-gui/` |
| Text invisible / error about font | `theme.font` doesn't match a font in the `.gui` file |
| Icons/textures show as plain boxes | Atlas not in the GUI Textures list under `ui_assets` (or `theme.icon_atlas`), or flipbook name misspelled |
| Taps do nothing | Missing `acquire_input_focus`, `touch` binding, or you don't call `ui:on_input` |
| Text shows literal `<color=…>` | Markup is escaped: `rich = false`, or the widget is an editable textarea |
| Markup stripped, no colours | Engine lacks `gui.get_layout_objects` (pre-1.14.2). Use plain text, or force with `dgui.set_rich_support(true)` if your build supports it |
| Inline sprites upside-down | Flip `TX.SPRITE_Y_UP` in `dgui_text.lua` |
| Icon + text look off-centre | Text metrics measure markup differently on your engine; use `rich=false` for that widget or set sizes manually |
| Scrollview doesn't scroll | Content fits the box (`max_scroll = 0`). Run `ui:debug_scrollviews()` |
| Scrollview/tabview not filling a taller screen | Use `h_reserved` instead of a fixed `h`, and call `refresh_layout()` on resize |
| Slider drag offset on stretched windows | You aren't calling `refresh_layout()` on resize, so scale factors are stale |
| Editable textarea ignores keys | Missing `text`, `key_backspace`, `key_enter` bindings |
| Arrow / Home / End / Delete / Shift do nothing in a textarea | Add the optional bindings (`key_left`, `key_right`, `key_up`, `key_down`, `key_home`, `key_end`, `key_delete`, `key_shift`) |
| Selection boxes / caret drift away from the text lines | The line step was measured wrong. Set `TA.DEBUG = true` and read the printed value and source; set `line_height = <unscaled units>` on the textarea to pin it; call `ui:textarea_recalibrate(id)` after changing font or scale |
| Tap places the caret on the wrong character | `TA.DEBUG = true` prints clip coordinates → line → position per tap; compare with where you tapped. Taps use `gui.pick_node` on an invisible probe, so parent scale/position are handled — a wrong line points at `line_height` |
| Copy/Paste button blurs the textarea first | Add the button ids to the textarea's `keep_focus_ids` |
| `attempt to call field 'textarea_insert' (a nil value)` | `dgui.lua` is missing the `ui:textarea_*` wrapper block |
| Cannot select text in a read-only textarea | It is in rich mode: set `rich = false` (or `theme.rich_text = false`) and keep `selectable` on |
| Enter inserts two new lines | Report the platform; dragon-gui ignores `text` "\n" once a `key_enter` action has been seen |
| Two widgets behave as one | Duplicate `id` |
| Hidden widget leaves a gap in a tab panel | Tab panels don't reflow; put the widgets in a `vstack`/`scrollview` instead |