# TTS Lua API Learnings

## Object UI Positioning (Critical!)

TTS Object UI has a **counterintuitive coordinate system**. This was discovered through extensive trial and error.

### Position Axis

For `position="X Y Z"` on Object UI elements:
- **X** = left/right (relative to object)
- **Y** = forward/backward (depth)
- **Z** = **NEGATIVE values go UP** (counterintuitive!)

To place something above the model: `position="0 0 -150"` (negative Z)

### Rotation for Billboard-Style Panels

To create panels that stand upright and face the player (like billboards):

```
rotation="90 180 0"
```

- **90 on X** = tilts the panel to stand upright (from lying flat to vertical)
- **180 on Y** = faces the panel toward the player (models are rotated 180 on Y when assigned)
- **0 on Z** = no spin

### Complete Working Example

```lua
-- Get actual model height in world units
local bounds = self.getBounds()
local actualHeight = bounds['size']['y']

-- Calculate positions (negative Z = up, ~100 units per inch)
local toggleBarZ = -((actualHeight * 100) + 50)
local actionPanelZ = -((actualHeight * 100) + 220)

local xml = '<Panel position="0 0 ' .. toggleBarZ .. '" rotation="90 180 0" width="80" height="30">' ..
    '<Button onClick="myFunction">Menu</Button>' ..
'</Panel>'

self.UI.setXml(xml)
```

### Scale and origin (2026-12)

Object UI is a child of the object, so TTS multiplies its positions and sizes by the object's scale and hangs it from the object's origin. `getBounds()` is world space, with scale already applied. Using `getBounds().size.y * 100` as a UI offset counted scale twice: bars landed inside scaled-down models and far above scaled-up ones. The current formula in `buildActionPanelXml`:

```lua
local s = self.getScale().y
local topLocal = (bounds.center.y + bounds.size.y / 2 - self.getPosition().y) / s
local z = -((topLocal * 100) + (gap / s))   -- gap in "scale 1" UI units
-- and scale="1/s 1/s 1/s" on the outer panel so it's the same size on every model
```

### Don't measure a custom model in onLoad

Right after `setLuaScript` + `reload()`, `onLoad` runs before the custom mesh has loaded, and `getBounds()` returns TTS's loading placeholder. In the 2026-12 autosave every assigned model had stored ≈0.4233 as its height, tanks and infantry alike. Wait for the mesh first:

```lua
Wait.condition(
    function() Wait.frames(measure, 10) end,   -- bounds trail the flag by a few frames
    function() return not self.loading_custom end,
    20, measure)                                -- timeout: measure anyway
```

`scheduleUiMeasure` / `measureUiTop` in `perModelCode` are the working example.

### getBounds() vs getBoundsNormalized()

- **`getBounds()`** = Returns actual world-space dimensions. Different model geometries return different sizes. **Use this for positioning UI based on model size.**
- **`getBoundsNormalized()`** = Returns normalized values relative to object transform. Does NOT vary between different model geometries - only reflects scale changes.

### UI Units

Approximately **100 UI units = 1 inch** in TTS world space.

Formula for height above model:
```lua
local uiHeight = -((modelHeightInInches * 100) + spacerOffset)
```

### Rotation Reference (from TTS docs)

- **X rotation** = tilts like a dish (forward/back)
- **Y rotation** = tilts like a dish (side to side)
- **Z rotation** = turns like a steering wheel (in-plane spin)

### What NOT to do

These combinations were tried and failed:

| Position | Rotation | Result |
|----------|----------|--------|
| `"0 Y 0"` | `"0 180 0"` | Wrong position, still flat |
| `"0 Y 0"` | `"90 0 0"` | In ground, backwards |
| `"0 Y 0"` | `"-90 0 0"` | Standing but wrong position |
| `"0 0 +Z"` | `"180 180 0"` | Far below model |
| `"0 0 -Z"` | `"180 180 0"` | Correct height but flat |

Only `position="0 0 -Z"` with `rotation="90 180 0"` works correctly.

## Lua patterns: MoonSharp says "pattern too complex"

TTS runs Lua on MoonSharp, not stock Lua. Its pattern matcher throws `pattern too complex` on patterns that stock Lua handles fine. Hit in 2026-12 with a plain trim:

```lua
link:match("^%s*(.-)%s*$")  -- Lua Error <onSubmit>: pattern too complex
```

`luaparse` (`npm run lua:check`) can't catch this; it only fails at runtime in TTS. For new string handling in Global, use `string.find(s, needle, 1, true)` (plain) and character scans. The `trim`, `extractShareLink` and `removeAll` helpers above `importFromLink` in `mod.lua` are the pattern to copy. Older single-character patterns already in the mod (`gsub("%&", ...)`, `split("-")`) work, so don't rewrite those.

## Context menu in TTS v2: icons, submenus, checkmarks (2026-12)

`api.tabletopsimulator.com` is out of date. The game's bundled docs are current. Read them from the TTS install folder while the game is running: `.\tts.exe --json docs read object.md --set api` (page through with `--offset`/`--revision`), or `docs search "<term>"`.

v2's `addContextMenuItem` has:
- Positional form `self.addContextMenuItem(label, callback, keep_open, icon)`. `icon` is a bundled Material Design Icons name (`dice-6`, `shield`). An unknown name shows no icon.
- Table form `self.addContextMenuItem({ label=, callback= | children={...}, icon=, checked=, keep_open= })`. `children` makes a real submenu (up to 8 levels, 256 entries per call). `checked` draws a tick but doesn't toggle itself. Children inherit `keep_open`.
- Unknown fields raise a Lua error, and `pcall` catches it. Nothing exists for separators, section headers or shortcut hints. An unknown `icon` name registers without an error.
- To try API calls without a hand test, run Lua in the open game: `.\tts.exe --json call lua.run --args-file args.json`, where the file is `{"script": "..."}`. Spawn a temporary object, call the API in `pcall`, `destruct()` it, and `return` a string.
- Labels are snapshots that only change when the menu is reopened (matches the prototype finding that a rebuild greys out the open menu).

Found by hand test, not in the docs: BBCode colours labels, only the first empty-label row renders, leading spaces are trimmed, and the object's name and description show as the menu header, updating live.

## Object Script Lifecycle

### setLuaScript() Does NOT Trigger onLoad()

When assigning a Lua script to an object:

```lua
target.setLuaScript(luaCode)
target.reload()  -- REQUIRED for onLoad() to execute!
```

Without `reload()`, the script is set but `onLoad()` never runs.

## Nested String Delimiters in Lua

Cannot use `[[...]]` inside code that's already wrapped in `[[...]]`:

```lua
-- BAD - nested [[ ]] breaks
local perModelCode = [[
    local xml = [[<Panel>...</Panel>]]  -- SYNTAX ERROR
]]

-- GOOD - use string concatenation
local perModelCode = [[
    local xml = '<Panel>' ..
        '<Button>Click</Button>' ..
    '</Panel>'
]]
```

## Model Assignment Pattern

Models are rotated on assignment to face the player consistently:

```lua
target.setRotation({0, 180, 0})
target.reload()  -- Required for onLoad() to run and initialize UI
```

This means Object UI with `rotation="... 180 ..."` on Y will face toward the typical viewing angle.

**Note:** `reload()` IS required when the injected script needs `onLoad()` to run (e.g., to call `rebuildActionPanelXml()` for UI initialization). Without it, the script is set but `onLoad()` never executes.

## Inter-Object Communication

Objects can call functions on other objects using the `.call()` method:

```lua
-- Get all objects with a specific tag
local armyMates = getObjectsWithTag('OPRAFTTS_army_id_' .. armyId)

-- Call a function on each object
for _, armyMate in ipairs(armyMates) do
    if armyMate ~= self then  -- Skip self if needed
        armyMate.call('functionName')
    end
end
```

**Use case:** Closing all other menus in an army when one opens:
```lua
function closeMenuFromExternal()
    -- Function exposed for other objects to call
    self.UI.hide('action-panel')
    isActionPanelOpen = false
end

function toggleActionPanel()
    if not isActionPanelOpen then
        -- Close all other army menus first
        for _, mate in ipairs(getAllArmyMates()) do
            if mate ~= self then
                mate.call('closeMenuFromExternal')
            end
        end
    end
    -- Then open this one...
end
```

## Wait.frames() for Deferred Operations

When rebuilding UI with `setXml()`, state is reset. Use `Wait.frames()` to restore state after the UI initializes:

```lua
function rebuildActionPanelXml()
    local wasOpen = isActionPanelOpen
    self.UI.setXml(xml)
    isActionPanelOpen = false  -- Reset by setXml

    -- Restore state after 1 frame (UI needs time to initialize)
    if wasOpen then
        Wait.frames(function()
            self.UI.show('action-panel')
            isActionPanelOpen = true
        end, 1)
    end
end
```

## Dynamic UI Positioning with Offsets

Store per-object position/rotation offsets in memo for user adjustability:

```lua
-- In memo:
menuHeightOffset = 0,      -- Additive offset to Z position
menuRotationOffset = 0,    -- Additive fireman's-pole yaw offset

-- In buildActionPanelXml():
local heightOffset = decodedMemo['menuHeightOffset'] or 0
local rotationOffset = decodedMemo['menuRotationOffset'] or 0

local toggleBarZ = -((actualHeight * 100) + 80 + heightOffset)
```

### Spinning a floating panel around a vertical pivot (fireman's-pole yaw)

> Reach for this when the user asks to "spin the panel around a vertical pivot",
> "rotate the menu so it keeps facing me", "turn the UI sideways", "have the
> floating UI rotate with the model", or anything else that implies yaw around
> the world-up axis.

Object UI's local frame has Z as the up-axis (same frame as "negative Z = up"
for position). So for a flat-by-default panel the rotation axes map to:

- **X rotation** = pitch (tilts forward/back)
- **Y rotation** = roll (tilts side to side — the see-saw)
- **Z rotation** = yaw (fireman's-pole spin around the vertical axis) ← this one

**Putting yaw on Y is the classic mistake.** Y rotation pivots the panel around
the forward/back axis and tilts it like a see-saw (one side of the panel lifts
up, the other dips down). It looks wrong immediately. Yaw must be on Z.

Don't try to bake yaw into the billboard rotation directly either — once X=90
is applied, adding Y or Z to the same rotation string runs into gimbal-lock
weirdness. Instead, **split the rotations across two nested panels** so TTS
composes them as quaternions (outer-yaw ∘ inner-billboard):

```lua
local yawRotation = "0 0 " .. rotationOffset      -- Z, not Y
local menuRotation = "90 180 0"                    -- billboard (X=90 upright, Y=180 face player)

local xml = '<Panel id="action-panel" position="0 0 ' .. z .. '" rotation="' .. yawRotation .. '" ...>' ..
    '<Panel rotation="' .. menuRotation .. '" ...>' ..
        -- content
    '</Panel>' ..
'</Panel>'
```

The outer panel keeps the `id` (so `self.UI.show/hide` still works) and owns
the position + yaw. The inner panel owns the billboard tilt. Apply this
pattern to **every** floating-UI element you want to rotate together (menu,
stat bars, any other billboard panels) — driving them all from the same
`yawRotation` keeps them visually aligned.

Adjustment functions:
```lua
function moveMenuUp()
    local currentOffset = decodedMemo['menuHeightOffset'] or 0
    updateMemo({ menuHeightOffset = currentOffset + 20 })
    rebuildActionPanelXml()
end
```

## UI Element Visibility and Attributes

Dynamically show/hide elements and modify attributes:

```lua
self.UI.show('element-id')
self.UI.hide('element-id')
self.UI.setAttribute('element-id', 'rotation', '90 180 180')
self.UI.setValue('element-id', 'new text')
```

**Panel rotation trick:** Flip a "^" character to look like "v" by rotating 180° on Z:
```lua
-- Normal: rotation="90 180 0" shows ^
-- Flipped: rotation="90 180 180" shows ^ upside down (like v)
```
