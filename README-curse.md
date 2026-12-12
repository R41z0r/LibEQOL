# LibEQOL

Quality-of-life toolkit for WoW addons. Ships the Edit Mode helper sublib `LibEQOLEditMode-1.0` (selection overlays, dialogs, widgets) and the Settings helper sublib `LibEQOLSettingsMode-1.0` (helpers for the Blizzard Settings UI).

## What you get

- With Snap enabled, drag a frame to align it with eligible Blizzard or addon frames. Moving the target later leaves your frame in place. Save the position from your `AddFrame` callback as usual.
- Click overlapping frames to choose which one to edit. The owning addon opens its settings and the previous Edit Mode dialog closes.
- The manager eye toggles selection overlays across participating addons. The optional eye in a frame's settings controls just that overlay.
- The visibility menu groups registered rows by addon. Hover over a row to highlight its visible overlays. Search by frame label, category or addon. **Show all** and **Hide all** affect only enabled matches. Esc clears the search.
- Register frames with `AddFrame` and add settings with `AddFrameSettings`. Blizzard Edit Mode supports dragging, arrow-key nudging, reset buttons and pooled settings controls.
- Settings Mode: helper layer for Blizzard Settings, powered by the same widget factory (checkbox/dropdown/multi dropdown/slider/color/sound); requires a unique `SetVariablePrefix` per addon to avoid collisions; supports per-control prefixes/variables, notify hooks, and "New" badges with auto-prefixed IDs.

## Requirements

- WoW Retail or WoW Forever (uses Blizzard Edit Mode and Settings APIs)
- LibStub for public embeds. The private Edit Mode embed works without LibStub.

## Install / embed

- Standalone: drop `LibEQOL` into `Interface/AddOns` and enable it (loads automatically).
- Public embed: load LibStub first, place the library under `libs/` and include `LibEQOL.xml`:
  ```
  <Include file="libs/LibEQOL/LibEQOL.xml" />
  ```

- Private Edit Mode embed: include `libs/LibEQOL/LibEQOLEditModePrivate.xml`. In your next Lua file, use `local _, addon = ...` and `local EditMode = addon.LibEQOLEditMode` instead of the LibStub lookup.

## Quick start (Edit Mode)

```lua
local EditMode = LibStub("LibEQOLEditMode-1.0")

EditMode:AddFrame(MyFrame, function(frame, layoutName, point, x, y)
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, point, x, y)
end, { point = "CENTER", x = 0, y = 0 })

EditMode:AddFrameSettings(MyFrame, {
    {
        name = "Show title",
        kind = EditMode.SettingType.Checkbox,
        default = true,
        get = function(layout) return MyDB[layout].showTitle end,
        set = function(layout, value) MyDB[layout].showTitle = value end,
    },
})
```

To list a registered frame in the visibility menu, call `EditMode:AddManagerToggle` with `frame`, `label`, `addonName` and a unique `id`. Use addon-specific IDs for both toggles and categories with LibStub. If you own the panel configuration, `EditMode:ConfigureManagerTogglePanel({})` enables the searchable menu even with one instance.

[Public and private embed examples](https://github.com/R41z0r/LibEQOL/wiki/cross-addon-edit-mode) cover the shared features of Blizzard Edit Mode. The optional native manager is separate.

## Quick start (Settings Mode)

```lua
local SettingsLib = LibStub("LibEQOLSettingsMode-1.0")
SettingsLib:SetVariablePrefix("MyAddon_") -- required, unique per addon

local root = SettingsLib:CreateRootCategory("My AddOn")
SettingsLib:CreateCheckbox(root, {
    key = "ShowTitle",
    name = "Show title",
    default = true,
    get = function() return MyDB.showTitle end,
    set = function(value) MyDB.showTitle = value end,
    desc = "Toggle the title text on your frame.",
})
SettingsLib:CreateSlider(root, {
    key = "Scale",
    name = "Scale",
    min = 0.5, max = 2, step = 0.05,
    default = 1,
    get = function() return MyDB.scale end,
    set = function(value) MyDB.scale = value end,
    formatter = function(value) return string.format("%.2fx", value) end,
})
```

## Tips

- Use `SetFrameDragEnabled` or `dragEnabled` to control dragging. Set `enableOverlayToggle = true` to add the per-frame eye.
- Call `EditMode.internal:RefreshSettings()` after you change data that controls `isEnabled`/`disabled` logic on visible rows.
- For public embeds, load LibStub before `LibEQOL.lua` and list `LibEQOL` in `OptionalDeps` if you load on demand.
