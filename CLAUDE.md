# AikoQoL Guidelines & Development Rules

## 1. Core Architecture & Defaults Policy
- **All modules and feature checkboxes MUST be disabled by default:**
  In `Core/Defaults.lua`, every module definition inside `ns.Defaults.profile.modules` must have `enabled = false`, and all toggleable sub-option checkboxes inside each module must also default to `false`. Modules and sub-features should never activate or hook into game systems unless explicitly enabled by the player.

## 2. Code Organization
- `Core/`: Addon lifecycle (`App.lua`), Database & SavedVariables repository (`Repository.lua`), defaults (`Defaults.lua`), and module services (`*Service.lua`).
- `UI/`: Settings descriptors (`SettingsDescriptors.lua`), UI control factories (`SettingsControls.lua`), and settings panel builders (`SettingsPanel.lua`).
- `Locales/`: English (`enUS.lua`) and Russian (`ruRU.lua`) localization strings.

## 3. UI/UX Constraints & Design System
- **Blizzard Font Hierarchy:**
  - Headers: `GameFontNormal` / `GameFontNormalLarge` (Blizzard Gold `#ffd100`).
  - Body: `GameFontHighlight` / `GameFontHighlightSmall` (White `#ffffff`).
  - Muted hints / captions: `GameFontDisable` / `GameFontDisableSmall` (Muted Gray `#808080`).
- **Layout & Spacing Rhythm:**
  - Strict 4px/8px grid (offsets and paddings must be multiples of 4 or 8: 4, 8, 12, 16, 24, 32).
  - Strictly **integer values only** for sizes, coordinates, and font sizes (no floating-point values).
- **Cascading State Feedback:**
  - When a parent module checkbox (`Enabled`) is toggled off, immediately dim and disable dependent child controls (`widget:Disable()`, font set to disabled gray).
  - Register all module keys in `Controls:ApplyModuleStates()`.

## 4. Taint & Performance Policy
- Zero taint on Blizzard secure frames (`FriendsFrame`, `LFGBrowseFrame`, `SocialUIFrame`, `UIPanel`).
- Never replace secure Blizzard methods directly; use `hooksecurefunc` or isolated providers.
- Maintain event diet: unregister heavy combat or list update events when frames are hidden.

## 5. Git & Workflow Policy
- **Never automatically commit, tag, or push changes.**
- Always apply changes locally, inform what was changed, and wait for in-game testing (`/reload`) and explicit user confirmation before committing.
