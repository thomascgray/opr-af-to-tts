require("vscode/console")
-- OPR AF to TTS by Tombola
local army = {}
local armyId = nil; -- the army ID relative to OPR AF to TTS
local gameSystemToAssign = nil; -- the game system we're assigning, so models know what they are (for their right click menus)
local rulesVersionToAssign = nil; -- nil for lists saved before the app stamped a rules version (pre-3.6 skirmish wounds)

local notecardGuid = 'e73b3a'
local oprAfToTtsLink = ""
local activeArmyListCardIndex = nil;

local nameOfModelAssigning = nil;
local nameToAssign = nil;
local descriptionToAssign = nil;
local unitIdToAssign = nil;
local originalToughValueToAssign = nil;
local originalCasterValueToAssign = nil;
local armyNameToAssign = nil;
local unitColorToAssign = nil;
local unitColorAssignments = {}  -- Maps unitId -> color for consistent unit coloring
local pickedUpObjectToAssign = nil  -- Held object waiting for its drop to be assigned (onObjectPickUp/onObjectDrop)

-- Global Font Scaling Constants
local GLOBAL_FONT_SCALING = {
    name_base = 26,
    name_decrease = 4,
    loadout_base = 20,
    loadout_decrease = 2
}

-- Referenced by every broadcast error; was used for years without being defined, so errors printed in the default colour
ERROR_RED = {1, 0.3, 0.3}

local NOT_A_SHARE_LINK_ERROR = "That doesn't look like an OPR AF to TTS share link. It should contain save-list?listId="

-- The paste panel. Lives here rather than in the save's Global UI tab so it is versioned with the Lua.
-- Every colour is explicit: TTS v2 changed the XML UI defaults and the old panel's input text rendered invisible.
-- Children use layout groups, not absolute `position`, because v2 placed the old absolute offsets outside the panel.
GLOBAL_UI_XML = [[
<Panel id="main-panel" width="560" height="300" color="rgba(0,0,0,0.85)"
  allowDragging="true" returnToOriginalPositionWhenReleased="false">
  <VerticalLayout padding="30 30 45 30" spacing="12"
    childForceExpandHeight="false" childForceExpandWidth="true" childAlignment="MiddleCenter">
    <Text preferredHeight="44" alignment="MiddleCenter" fontSize="16" fontStyle="Bold" color="#FFFFFF">Paste in your OPR AF → TTS shareable link URL and hit submit</Text>
    <Text preferredHeight="20" alignment="MiddleCenter" fontSize="12" fontStyle="Italic" color="#d0d7de">Ctrl+V not working? Paste the link into chat instead.</Text>
    <!-- The placeholder is a grey Text laid over the field, not the InputField's placeholder attribute:
         TTS draws that as a faded textColor, so it looked like pasted white text. onTextInputChange hides it. -->
    <Panel preferredHeight="40">
      <InputField
        id="opr-af-to-tts-share-link"
        width="100%"
        height="100%"
        lineType="SingleLine"
        onValueChanged="onTextInputChange"
        fontSize="16"
        textColor="#FFFFFF"
        colors="#1f2d3a|#2c3e50|#2c3e50|#1f2d3a"
        caretColor="#FFFFFF"
        selectionColor="rgba(52,152,219,0.6)"
        placeholder=" "
      />
      <!-- placeholder=" " stops TTS drawing its default "Enter text...". The field draws its text near the
           top, not centred, so the hint is anchored UpperLeft to sit where typed text appears. -->
      <Text id="opr-af-to-tts-share-link-hint" raycastTarget="false" width="480" height="30"
        rectAlignment="UpperLeft" offsetXY="10 -4" alignment="UpperLeft" fontSize="16" fontStyle="Italic"
        color="#7f8c8d">https://opr-af-to-tts.netlify.app/.netlify/functions/save-list?listId=123</Text>
    </Panel>
    <HorizontalLayout preferredHeight="50" childForceExpandWidth="false" childAlignment="MiddleCenter">
      <Button onClick="onSubmit" preferredWidth="160" preferredHeight="50" fontSize="18" fontStyle="Bold"
        textColor="#FFFFFF" colors="#2c3e50|#34495e|#1f2d3a|#2c3e50">Submit</Button>
    </HorizontalLayout>
  </VerticalLayout>
  <Button onClick="onCloseInput" width="30" height="30" rectAlignment="UpperRight" offsetXY="-10 -10"
    fontSize="16" fontStyle="Bold" textColor="#FFFFFF" colors="#e74c3c|#ff6b5b|#c0392b|#e74c3c">X</Button>
</Panel>
]]

-- Unit Color Palette for visual distinction (20 colors)
local UNIT_COLORS = {
    {0, 0, 255},        -- Blue
    {255, 0, 0},        -- Red
    {0, 255, 0},        -- Green
    {255, 255, 0},      -- Yellow
    {255, 0, 255},      -- Magenta
    {0, 255, 255},      -- Cyan
    {255, 128, 0},      -- Orange
    {128, 0, 255},      -- Purple
    {0, 128, 0},        -- Dark Green
    {128, 128, 0},      -- Olive
    {255, 192, 204},    -- Pink
    {0, 0, 128},        -- Navy
    {128, 64, 0},       -- Brown
    {192, 192, 192},    -- Silver
    {255, 215, 0},      -- Gold
    {0, 128, 128},      -- Teal
    {128, 0, 0},        -- Maroon
    {128, 128, 255},    -- Light Blue
    {255, 128, 128},    -- Salmon
    {128, 255, 128},    -- Light Green
}
local unitColorIndexCounter = 0  -- Track which color to assign next

-- When saving, remove the --lua
-- local perModelCode = [[
local perModelCode = [[
    function tablelength(T)
        local c = 0
        for _ in pairs(T) do c = c + 1 end
        return c
    end

    function numOrMin(a, b) return (a < b) and b or a end
    function numOrMax(a, b) return (a > b) and b or a end

    function mergeTables(t1, t2)
        local out = {}
        for k, v in pairs(t1) do out[k] = v end
        for k, v in pairs(t2) do out[k] = v end
        return out
    end

    -- Constants
    local MEASURING_RADII = {3, 6, 9, 12, 18, 24, 30}
    local FONT_SCALING = {
        name_base = 26,
        name_decrease = 4,
        loadout_base = 20,
        loadout_decrease = 2
    }

    -- Game System Helper Functions
    function isTraditionalSystem(gameSystem)
        return gameSystem == 'gf' or gameSystem == 'aof' or gameSystem == 'aofr'
    end

    function isSkirmishSystem(gameSystem)
        return gameSystem == 'aofs' or gameSystem == 'gff'
    end

    -- Quest lists use skirmish-sized units but the Shaken rule, not Stunned
    function isQuestSystem(gameSystem)
        return gameSystem == 'aofq' or gameSystem == 'aofqai' or gameSystem == 'gfsq' or gameSystem == 'gfsqai'
    end

    -- Pre-3.6 skirmish added 5 wounds on top of Tough. Models assigned from a list
    -- with no rulesVersion (saved before 3.6, or by an older mod) keep that.
    -- Any non-nil rulesVersion means 3.6 or later: wounds = Tough.
    function usesLegacySkirmishWounds(decodedMemo)
        return isSkirmishSystem(decodedMemo['gameSystem']) and decodedMemo['rulesVersion'] == nil
    end

    -- Memo Update Helper
    function updateMemo(updates)
        local decodedMemo = JSON.decode(self.memo)
        self.memo = JSON.encode(mergeTables(decodedMemo, updates))
    end

    -- Generic Toggle Function for Unit-wide Status
    function toggleUnitStatus(statusField, statusName)
        local decodedMemo = JSON.decode(self.memo)
        local unitMates = getAllUnitMates()
        printToAll("'" .. decodedMemo['unitName'] .. "' toggled " .. statusName)

        for _, unitMate in ipairs(unitMates) do
            local mateMemo = JSON.decode(unitMate.memo)
            unitMate.memo = JSON.encode(mergeTables(mateMemo, {
                [statusField] = not decodedMemo[statusField]
            }))
            unitMate.call('rebuildContext')
            unitMate.call('rebuildStatusEffectThings')
        end
    end

    function onLoad()
        local bounds = self.getBoundsNormalized();
        modelSizeX = bounds['size']['x'];
        modelSizeY = bounds['size']['y'];
        local decodedMemo = JSON.decode(self.memo)

        measuringCircle = {
            color             = {255, 255, 255, 0.9}, --RGB color of the circle
            radius            = 0,           --radius of the circle around the object
            steps             = 64,          --number of segments that make up the circle
            thickness         = 0.05,         --thickness of the circle line
            vertical_position = 0.5,         --vertical height of the circle relative to the object
        }

        isActivatedCircle = {
            color             = {46 / 255, 204 / 255, 113 / 255, 1}, --RGB color of the circle
            radius            = 0,           --radius of the circle around the object
            steps             = 16,          --number of segments that make up the circle
            thickness         = 0.1,         --thickness of the circle line
        }

        isShakenCircle = {
            color             = {241 / 255, 196 / 255, 15 / 255, 1}, --RGB color of the circle
            radius            = 0,           --radius of the circle around the object
            steps             = 5,          --number of segments that make up the circle
            thickness         = 0.2,         --thickness of the circle line
        }

        isStunnedCircle = {
            color             = {231 / 255, 76 / 255, 60 / 255, 1}, --RGB color of the circle
            radius            = 0,           --radius of the circle around the object
            steps             = 6,          --number of segments that make up the circle
            thickness         = 0.2,         --thickness of the circle line
        }

        rebuildContext();
        rebuildStatusEffectThings();
        rebuildName();
        rebuildActionPanelXml();
        applyHighlightFromMemo();  -- TTS doesn't persist highlights across save/reload
    end

    -- Hover hotkeys — live on the model itself so they travel with the object
    -- when a user saves it to their library and loads it into a new map
    -- without the mod's Global script. TTS fires this event on every object's
    -- script (not just the hovered one), so each instance gates on
    -- `getHoverObject() == self` and only the hovered model acts.
    function onScriptingButtonDown(index, player_color)
        local player = Player[player_color]
        if player == nil then return end
        if player.getHoverObject() ~= self then return end

        -- In the mod's host map, keys 1/2 drive the assignment flow; defer to
        -- Global for those while an assignment is pending. In a new map where
        -- the mod isn't loaded, Global.call returns nil (function missing) so
        -- this short-circuits to false and hotkeys run unconditionally.
        if Global.call('isAssigning') then return end

        local decodedMemo = JSON.decode(self.memo)
        local gameSystem = decodedMemo['gameSystem']
        local hasTough = decodedMemo['originalToughValue'] ~= 0 or usesLegacySkirmishWounds(decodedMemo)
        local hasCaster = decodedMemo['originalCasterValue'] ~= 0

        if index == 1 then
            toggleActionPanel()
        elseif index == 2 and hasTough then
            hpDown()
        elseif index == 3 and hasTough then
            hpUp()
        elseif index == 4 and hasCaster then
            spellTokensDown()
        elseif index == 5 and hasCaster then
            spellTokensUp()
        elseif index == 6 then
            cycleMeasuringRadius()
        end
    end

    -- Adjust a numeric memo field by delta, announce, and refresh the panel.
    -- No name rebuild — HP/SP are shown by the floating stat bars, not the name.
    function adjustStat(field, delta, verb)
        local decodedMemo = JSON.decode(self.memo)
        printToAll("'" .. decodedMemo['unitName'] .. "' " .. verb)
        updateMemo({ [field] = decodedMemo[field] + delta })
        rebuildActionPanelXml()
    end

    function hpUp()            adjustStat('currentToughValue',   1, 'gained 1 HP.') end
    function hpDown()          adjustStat('currentToughValue',  -1, 'lost 1 HP.') end
    function spellTokensUp()   adjustStat('currentCasterValue',  1, 'gained 1 Spell Token.') end
    function spellTokensDown() adjustStat('currentCasterValue', -1, 'lost 1 Spell Token.') end

    function toggleActivated(player_color)
        toggleUnitStatus('isActivated', 'activation')
    end

    function toggleStunned(player_color)
        toggleUnitStatus('isStunned', 'Stunned')
    end

    function toggleShaken(player_color)
        toggleUnitStatus('isShaken', 'Shaken')
    end

    -- Grouped-boolean unit toggle for UI flags: if any mate has the flag
    -- explicitly false, flip ALL mates on. Otherwise (all on) flip them all
    -- off. Missing flags (pre-upgrade models) count as on, matching the
    -- default-visible treatment used elsewhere.
    function toggleUnitUiFlag(flagField)
        local unitMates = getAllUnitMates()

        local anyOff = false
        for _, unitMate in ipairs(unitMates) do
            if JSON.decode(unitMate.memo)[flagField] == false then
                anyOff = true
                break
            end
        end
        local newValue = anyOff

        for _, unitMate in ipairs(unitMates) do
            local mateMemo = JSON.decode(unitMate.memo)
            unitMate.memo = JSON.encode(mergeTables(mateMemo, {
                [flagField] = newValue
            }))
            unitMate.call('rebuildActionPanelXml')
            unitMate.call('rebuildContext')  -- right-click ☐/☑ labels
        end
    end

    -- Per-model variant: flips the flag on self only.
    function toggleModelUiFlag(flagField)
        local decodedMemo = JSON.decode(self.memo)
        local current = decodedMemo[flagField]
        if current == nil then current = true end
        updateMemo({ [flagField] = not current })
        rebuildActionPanelXml()
        rebuildContext()
    end

    function toggleHpBar(player_color)        toggleUnitUiFlag('showHpBar')        end
    function toggleSpBar(player_color)        toggleUnitUiFlag('showSpBar')        end
    function toggleMeasuringBar(player_color) toggleUnitUiFlag('showMeasuringBar') end

    function toggleHpBarModel(player_color)        toggleModelUiFlag('showHpBar')        end
    function toggleSpBarModel(player_color)        toggleModelUiFlag('showSpBar')        end
    function toggleMeasuringBarModel(player_color) toggleModelUiFlag('showMeasuringBar') end

    -- Shared palette for the Measuring Ring Colour and Unit Highlight pickers.
    -- Each named colour has a light (full-saturation UI palette hex) and dark
    -- (~0.6 luminance) variant, rendered as two rows in each picker.
    PALETTE = {
        {name = 'white',  light = {hex = '#ffffff', rgb = {1, 1, 1}},                              dark = {hex = '#999999', rgb = {153/255, 153/255, 153/255}}},
        {name = 'red',    light = {hex = '#e74c3c', rgb = {231/255, 76/255, 60/255}},              dark = {hex = '#962d22', rgb = {150/255, 45/255, 34/255}}},
        {name = 'orange', light = {hex = '#e67e22', rgb = {230/255, 126/255, 34/255}},             dark = {hex = '#8a4b14', rgb = {138/255, 75/255, 20/255}}},
        {name = 'yellow', light = {hex = '#f1c40f', rgb = {241/255, 196/255, 15/255}},             dark = {hex = '#907509', rgb = {144/255, 117/255, 9/255}}},
        {name = 'green',  light = {hex = '#2ecc71', rgb = {46/255, 204/255, 113/255}},             dark = {hex = '#1b7a43', rgb = {27/255, 122/255, 67/255}}},
        {name = 'blue',   light = {hex = '#3498db', rgb = {52/255, 152/255, 219/255}},             dark = {hex = '#1f5b83', rgb = {31/255, 91/255, 131/255}}},
        {name = 'purple', light = {hex = '#9b59b6', rgb = {155/255, 89/255, 182/255}},             dark = {hex = '#5d356d', rgb = {93/255, 53/255, 109/255}}},
        {name = 'pink',   light = {hex = '#e84393', rgb = {232/255, 67/255, 147/255}},             dark = {hex = '#8b2858', rgb = {139/255, 40/255, 88/255}}},
    }

    -- Look up an {r,g,b} triple from a button id like 'ring-color-red-light'
    -- or 'highlight-color-blue-dark'. Returns nil if the id doesn't match.
    function paletteLookup(id, prefix)
        local name, variant = id:match('^' .. prefix .. '%-(.-)%-(.+)$')
        if not name then return nil end
        for _, p in ipairs(PALETTE) do
            if p.name == name then
                return (variant == 'dark') and p.dark.rgb or p.light.rgb
            end
        end
        return nil
    end

    -- Button onClick handler. Reads the colour preset from the element id.
    function setRingColor(player, value, id)
        local color = paletteLookup(id, 'ring%-color')
        if not color then return end

        for _, unitMate in ipairs(getAllUnitMates()) do
            local mateMemo = JSON.decode(unitMate.memo)
            unitMate.memo = JSON.encode(mergeTables(mateMemo, { measuringRingColor = color }))
            unitMate.call('rebuildStatusEffectThings')
            unitMate.call('rebuildActionPanelXml')  -- so the measuring-bar text recolours too
        end
    end

    -- Unit Highlight: applies a persistent TTS Object highlight to every model
    -- in the unit. Click a colour to set; Clear Highlight to remove. The chosen
    -- colour is stored in each mate's memo so we can re-apply on onLoad.
    --
    -- `previouslyAppliedHighlight` is a script-local (not memo-persisted)
    -- cache of the colour currently drawn by TTS, so we can pass it back to
    -- `highlightOff` when switching colours.
    previouslyAppliedHighlight = nil

    function applyHighlightFromMemo()
        local decodedMemo = JSON.decode(self.memo)
        local newColor = decodedMemo['unitHighlightColor']

        if previouslyAppliedHighlight then
            self.highlightOff(previouslyAppliedHighlight)
            previouslyAppliedHighlight = nil
        end

        if newColor then
            self.highlightOn(newColor)
            previouslyAppliedHighlight = newColor
        end
    end

    function setHighlightColor(player, value, id)
        local color = paletteLookup(id, 'highlight%-color')
        if not color then return end

        for _, unitMate in ipairs(getAllUnitMates()) do
            local mateMemo = JSON.decode(unitMate.memo)
            unitMate.memo = JSON.encode(mergeTables(mateMemo, { unitHighlightColor = color }))
            unitMate.call('applyHighlightFromMemo')
        end
    end

    function clearUnitHighlight()
        for _, unitMate in ipairs(getAllUnitMates()) do
            local mateMemo = JSON.decode(unitMate.memo)
            -- `false` rather than nil: mergeTables only iterates non-nil keys,
            -- so nil wouldn't actually clear the field from the encoded memo.
            unitMate.memo = JSON.encode(mergeTables(mateMemo, { unitHighlightColor = false }))
            unitMate.call('applyHighlightFromMemo')
        end
    end

    function getAllUnitMates()
        local decodedMemo = JSON.decode(self.memo)
        local unitObjects = getObjectsWithTag('OPRAFTTS_unit_id_' .. decodedMemo['unitId'])
        return unitObjects
    end

    function getAllArmyMates()
        local decodedMemo = JSON.decode(self.memo)
        local armyObjects = getObjectsWithTag('OPRAFTTS_army_id_' .. decodedMemo['armyId'])
        return armyObjects
    end

    function selectAllUnit(playerOrColor)
        -- Context-menu callbacks pass a color string; Object UI Button onClick
        -- passes a Player object. Normalize to a color string.
        local color = playerOrColor
        if type(color) ~= 'string' then
            color = playerOrColor.color
        end

        local unitMates = getAllUnitMates()
        for _, unitMate in ipairs(unitMates) do
            unitMate.addToPlayerSelection(color)
        end
    end

    function countUnit(player_color)
        local unitMates = getAllUnitMates();
        local decodedMemo = JSON.decode(self.memo)
        printToAll("Unit '" .. decodedMemo['unitName'] .. "' has " .. tablelength(unitMates) .." models remaining.")
    end

    function deactivateArmy()
        local armyMates = getAllArmyMates();
        local decodedMemo = JSON.decode(self.memo)
        printToAll("'" .. decodedMemo['armyNameToAssign'] .. "' deactivated")

        for _, armyMate in ipairs(armyMates) do
            armyMate.memo = JSON.encode(mergeTables(JSON.decode(armyMate.memo), {
                isActivated = false,
            }))

            armyMate.call('rebuildContext');
            armyMate.call('rebuildStatusEffectThings');
        end
    end

    function armyRefreshSpellTokens()
        local armyMates = getAllArmyMates();
        local decodedMemo = JSON.decode(self.memo)
        printToAll("'" .. decodedMemo['armyNameToAssign'] .. "' Spell Tokens refreshed")

        for _, armyMate in ipairs(armyMates) do
            local armyMateMemo = JSON.decode(armyMate.memo);

            armyMate.memo = JSON.encode(mergeTables(armyMateMemo, {
                currentCasterValue = numOrMax(armyMateMemo['currentCasterValue'] + armyMateMemo['originalCasterValue'], 6),
            }))
            armyMate.call('rebuildActionPanelXml');
        end
    end

    -- code taken from https://pastebin.com/Y1tTQ8Yw with huge appreciation to the original author
    function getCircleVectorPoints(radius, steps, y, accountForScale)
        local bounds = self.getBoundsNormalized();
        local scale = self.getScale();

        local halfOfBaseWidth = bounds['size']['x'] / 2;
        local halfOfBaseLength = bounds['size']['z'] / 2;

        local xRadius = numOrMin(radius + halfOfBaseWidth, 0.4);
        local zRadius = numOrMin(radius + halfOfBaseLength, 0.4);

        -- if we account for scale, then 3'' will always be 3'' even if the model is scaled up
        if (accountForScale) then
            xRadius = xRadius / scale['x'];
            zRadius = zRadius / scale['z'];
        end

        local t = {}
        local d,s,c,r = 360/steps, math.sin, math.cos, math.rad
        for i = 0,steps do
            table.insert(t, {
                c(r(d*i)) * xRadius,                   -- x
                y,                                  -- y
                s(r(d*i)) * zRadius                 -- z
            })
        end
        return t
    end
    
    function cycleMeasuringRadius()
        local decodedMemo = JSON.decode(self.memo)

        local currentIndex = 0
        for i, radius in ipairs(MEASURING_RADII) do
            if measuringCircle.radius == radius then
                currentIndex = i
                break
            end
        end

        if currentIndex == 0 or currentIndex == #MEASURING_RADII then
            measuringCircle.radius = currentIndex == 0 and MEASURING_RADII[1] or 0
        else
            measuringCircle.radius = MEASURING_RADII[currentIndex + 1]
        end

    
        if measuringCircle.radius == 0 then
            printToAll("'" .. decodedMemo['unitName'] .. "' model measuring aura turned off")
        else
            printToAll("'" .. decodedMemo['unitName'] .. "' model measuring aura set to " .. measuringCircle.radius .. "''")
        end

        rebuildStatusEffectThings();
        rebuildActionPanelXml();
        -- The radius submenu ticks the current radius. Only safe because no open-menu item calls this.
        if CONTEXT_MENU_PROTOTYPE then rebuildContext() end
    end

    -- PROTOTYPE: the Measuring submenu picks a radius directly.
    function setMeasuringRadius(radius)
        local decodedMemo = JSON.decode(self.memo)
        measuringCircle.radius = radius
        printToAll("'" .. decodedMemo['unitName'] .. "' model measuring aura set to " .. radius .. "''")
        rebuildStatusEffectThings();
        rebuildActionPanelXml();
        rebuildContext()
    end

    -- Legacy function kept for backward compatibility with old models
    function cycleShowHideWoundsAndSpellTokens()
        -- HP/SP display is now handled by XML-based stat bars (always visible)
    end

    function rebuildStatusEffectThings()
        local decodedMemo = JSON.decode(self.memo)

        -- Sync measuring ring colour from memo (unit-wide; missing defaults to white)
        local ringColor = decodedMemo['measuringRingColor'] or {1, 1, 1}
        measuringCircle.color = {ringColor[1], ringColor[2], ringColor[3], 0.9}

        local vectorPointsTable = {}

        local scale = self.getScale();
        local heightForCircles = 0.4 / scale['y'];

        if (measuringCircle.radius > 0) then
            table.insert(vectorPointsTable, {
                points    = getCircleVectorPoints(measuringCircle.radius, measuringCircle.steps, measuringCircle.vertical_position, true),
                color     = measuringCircle.color,
                thickness = measuringCircle.thickness,
                rotation  = {0,0,0},
            })
        end
        if (decodedMemo['isActivated']) then
            table.insert(vectorPointsTable, {
                points    = getCircleVectorPoints(isActivatedCircle.radius, isActivatedCircle.steps, heightForCircles, true),
                color     = isActivatedCircle.color,
                thickness = isActivatedCircle.thickness,
                rotation  = {0,0,0},
            })
        end

        if (decodedMemo['isShaken']) then
            table.insert(vectorPointsTable, {
                points    = getCircleVectorPoints(isShakenCircle.radius, isShakenCircle.steps, heightForCircles + 0.2, true),
                color     = isShakenCircle.color,
                thickness = isShakenCircle.thickness,
                rotation  = {0,0,0},
            })
        end

        if (decodedMemo['isStunned']) then
            table.insert(vectorPointsTable, {
                points    = getCircleVectorPoints(isStunnedCircle.radius, isStunnedCircle.steps, heightForCircles + 0.2, true),
                color     = isStunnedCircle.color,
                thickness = isStunnedCircle.thickness,
                rotation  = {0,0,0},
            })
        end
    
        self.setVectorLines(vectorPointsTable)
    end

    -- Legacy function kept for backward compatibility with old models
    -- HP/SP display is now handled by XML-based stat bars in rebuildActionPanelXml()
    function rebuildXml()
        self.clearButtons();
    end

    -- Sets the tooltip name. HP and spell tokens are now shown by the floating
    -- stat bars, so only static info lives here — the base name for every
    -- system, plus the Tough rating for skirmish models that have one (it's a
    -- unit rating, not a current-state value, so it belongs in the name).
    function rebuildName()
        local decodedMemo = JSON.decode(self.memo)
        local nameToAssign = decodedMemo['nameToAssign']

        local gs = decodedMemo['gameSystem']
        if (isSkirmishSystem(gs) or isQuestSystem(gs)) and decodedMemo['originalToughValue'] ~= 0 then
            nameToAssign = nameToAssign .. "\r\nTough: " .. decodedMemo['originalToughValue']
        end

        -- PROTOTYPE: the right-click menu's header shows the name, and it updates while the
        -- menu is open, so live HP/SP go here (unit-wide opt-out: showStatsInName).
        if CONTEXT_MENU_PROTOTYPE and decodedMemo['showStatsInName'] ~= false then
            local stats = prototypeStatsLine(decodedMemo)
            if stats ~= '' then nameToAssign = nameToAssign .. '\r\n' .. stats end
        end

        self.setName(nameToAssign)
    end

    function measuringOff()
        local decodedMemo = JSON.decode(self.memo)
        measuringCircle.radius = 0;
        printToAll("'" .. decodedMemo['unitName'] .. "' Measuring Off")
        rebuildStatusEffectThings();
        rebuildActionPanelXml();
        if CONTEXT_MENU_PROTOTYPE then rebuildContext() end
    end

    function measuringOffArmy()
        local decodedMemo = JSON.decode(self.memo)

        local armyMates = getAllArmyMates();
        for _, armyMate in ipairs(armyMates) do
            armyMate.call('measuringOff');
        end
        
        printToAll("'" .. decodedMemo['armyNameToAssign'] .. "' Measuring Off")
        rebuildStatusEffectThings();

    end
    
    -- Menu position/rotation adjustment functions
    function adjustMenuOffset(field, delta)
        local decodedMemo = JSON.decode(self.memo)
        updateMemo({ [field] = (decodedMemo[field] or 0) + delta })
        rebuildActionPanelXml()
    end

    function moveMenuUp()      adjustMenuOffset('menuHeightOffset',    20) end
    function moveMenuDown()    adjustMenuOffset('menuHeightOffset',   -20) end
    function rotateMenuLeft()  adjustMenuOffset('menuRotationOffset', -15) end
    function rotateMenuRight() adjustMenuOffset('menuRotationOffset',  15) end

    function rebuildContext()
        self.clearContextMenu()
        local decodedMemo = JSON.decode(self.memo)
        local gameSystem = decodedMemo['gameSystem']

        if CONTEXT_MENU_PROTOTYPE then
            addPrototypeMenu(decodedMemo)
            return
        end

        self.addContextMenuItem("Toggle Menu", toggleActionPanel, false)
        self.addContextMenuItem("Activated", toggleActivated, false)
        if isTraditionalSystem(gameSystem) or isQuestSystem(gameSystem) then
            self.addContextMenuItem("Shaken", toggleShaken, false)
        end
        if isSkirmishSystem(gameSystem) then
            self.addContextMenuItem("Stunned", toggleStunned, false)
        end
        self.addContextMenuItem("Measuring", cycleMeasuringRadius, true)
    end

    -- PROTOTYPE (2026-12, task 8): player feedback wants the floating card gone and the
    -- CTAs back in the right-click menu. Findings so far are in TASKS/8-tts-v2-fixes.md.
    -- A mock of the real menu, replacing the normal one. Remove the flag before shipping.
    -- Re-adding items while the menu is open greys it out, so:
    --   counters (HP/SP/measuring) keep the menu open, with fixed labels, and the live
    --   numbers go in the name (rebuildName), which the menu header shows;
    --   toggles close the menu, so their ☐/☑ label can be rebuilt straight away.
    CONTEXT_MENU_PROTOTYPE = true

    -- Runs from rebuildName in every onLoad, so a nil value must not throw: `or 0`, as the stat bars do.
    function prototypeStatsLine(decodedMemo)
        local parts = {}
        if decodedMemo['originalToughValue'] ~= 0 or usesLegacySkirmishWounds(decodedMemo) then
            table.insert(parts, '[e74c3c]HP ' .. (decodedMemo['currentToughValue'] or 0) .. '[-]')
        end
        if decodedMemo['originalCasterValue'] ~= 0 then
            table.insert(parts, '[3498db]SP ' .. (decodedMemo['currentCasterValue'] or 0) .. '/6[-]')
        end
        return table.concat(parts, '   ')
    end

    -- toggleUnitUiFlag rebuilds each mate's floating UI (and with it the name) and menu.
    function prototypeToggleUnitFlag(flagField)
        return function() toggleUnitUiFlag(flagField) end
    end

    -- Army-wide, from a menu item that closes the menu, so the rebuild doesn't grey it out.
    function toggleArmyMenuStyle()
        local decodedMemo = JSON.decode(self.memo)
        local newStyle = decodedMemo['menuStyle'] == 'flat' and 'submenus' or 'flat'
        for _, armyMate in ipairs(getAllArmyMates()) do
            armyMate.call('setMenuStyle', newStyle)
        end
        printToAll("'" .. decodedMemo['armyNameToAssign'] .. "' right-click menu: " .. newStyle)
    end

    function setMenuStyle(style)
        updateMemo({ menuStyle = style })
        rebuildContext()
    end

    -- Round 7: TTS v2's table form of addContextMenuItem (icons, children = submenu,
    -- checked = tick). Not on api.tabletopsimulator.com; see CLAUDE/tts-lua-api-learnings.md.
    -- Icons are Material Design Icons names; an unknown name just shows no icon.
    -- A client without the table form throws, so fall back to the flat menu with emoji and
    -- ☐/☑ in the labels instead of icons and ticks.
    function addPrototypeMenu(decodedMemo)
        -- menuStyle is missing on models assigned before the switch existed: treat as submenus.
        local ok, err
        if decodedMemo['menuStyle'] == 'flat' then
            ok, err = pcall(addPrototypeMenuFlat, decodedMemo, true)
        else
            ok, err = pcall(addPrototypeMenuTree, decodedMemo)
        end
        if not ok then
            log('[OPR AF to TTS] context menu table form failed, using plain flat menu: ' .. tostring(err))
            self.clearContextMenu()
            addPrototypeMenuFlat(decodedMemo, false)
        end
    end

    function addPrototypeMenuTree(decodedMemo)
        local gameSystem = decodedMemo['gameSystem']
        local hasTough = decodedMemo['originalToughValue'] ~= 0 or usesLegacySkirmishWounds(decodedMemo)
        local hasCaster = decodedMemo['originalCasterValue'] ~= 0
        local add = function(entry) self.addContextMenuItem(entry) end
        local action = function(label, icon, fn, keepOpen, checked)
            return { label = label, icon = icon, callback = fn, keep_open = keepOpen == true, checked = checked }
        end

        -- Counters keep the menu open: labels are fixed, the live numbers are in the header (name).
        if hasTough then
            add(action('HP +1', 'heart-plus', hpUp, true))
            add(action('HP -1', 'heart-minus', hpDown, true))
        end
        if hasCaster then
            add(action('SP +1', 'creation', spellTokensUp, true))
            add(action('SP -1', 'creation-outline', spellTokensDown, true))
        end

        -- Toggles close the menu, and toggleUnitStatus rebuilds every mate's menu, so the tick is right on reopen.
        add(action('Activated', 'lightning-bolt', toggleActivated, false, decodedMemo['isActivated'] == true))
        if isTraditionalSystem(gameSystem) or isQuestSystem(gameSystem) then
            add(action('Shaken', 'alert', toggleShaken, false, decodedMemo['isShaken'] == true))
        end
        if isSkirmishSystem(gameSystem) then
            add(action('Stunned', 'alert-circle', toggleStunned, false, decodedMemo['isStunned'] == true))
        end

        local radii = {}
        for _, radius in ipairs(MEASURING_RADII) do
            table.insert(radii, action(radius .. '"', nil, function() setMeasuringRadius(radius) end, false,
                measuringCircle.radius == radius))
        end
        table.insert(radii, action('Off', 'close-circle-outline', measuringOff, false, measuringCircle.radius == 0))
        add({ label = 'Measuring', icon = 'ruler', children = radii })

        add({ label = 'Unit', icon = 'account-group', children = {
            action('Select Unit', 'select-group', selectAllUnit),
            action('Count Unit', 'counter', countUnit),
        } })

        add({ label = 'Army', icon = 'flag', children = {
            action('Deactivate All', 'pause-circle-outline', deactivateArmy),
            action('Refresh Spell Tokens', 'refresh', armyRefreshSpellTokens),
            action('Measuring Off', 'ruler', measuringOffArmy),
        } })

        -- Unit-wide, same as the full panel's Floating UI Visibility row. A missing flag means shown.
        local rendering = {}
        if hasTough then
            table.insert(rendering, action('Floating HP Bar', nil, prototypeToggleUnitFlag('showHpBar'), false, decodedMemo['showHpBar'] ~= false))
        end
        if hasCaster then
            table.insert(rendering, action('Floating SP Bar', nil, prototypeToggleUnitFlag('showSpBar'), false, decodedMemo['showSpBar'] ~= false))
        end
        table.insert(rendering, action('Floating Measuring Bar', nil, prototypeToggleUnitFlag('showMeasuringBar'), false, decodedMemo['showMeasuringBar'] ~= false))
        if hasTough or hasCaster then
            local stats = (hasTough and hasCaster) and 'HP/SP' or (hasTough and 'HP' or 'SP')
            table.insert(rendering, action(stats .. ' in Model Name', nil, prototypeToggleUnitFlag('showStatsInName'), false, decodedMemo['showStatsInName'] ~= false))
        end
        table.insert(rendering, action('Full Config', 'cog', toggleActionPanel))
        table.insert(rendering, action('Switch to Flat Menu', 'format-list-bulleted', toggleArmyMenuStyle))
        add({ label = 'Rendering', icon = 'eye', children = rendering })
    end

    -- One list with section headers. With useTableForm it uses the same icons and ticks as the
    -- submenu tree; without (older clients) the icon becomes an emoji and the tick a ☐/☑ in the label.
    function addPrototypeMenuFlat(decodedMemo, useTableForm)
        local gameSystem = decodedMemo['gameSystem']
        local hasTough = decodedMemo['originalToughValue'] ~= 0 or usesLegacySkirmishWounds(decodedMemo)
        local hasCaster = decodedMemo['originalCasterValue'] ~= 0
        local noop = function() end
        local header = function(text) self.addContextMenuItem('[f1c40f]' .. text .. '[-]', noop, true) end
        -- Plain leading spaces are trimmed and unicode spaces garble, so indent with invisible text.
        local indent = '[00000000]___[-]'
        -- checked: nil for plain actions, true/false for toggles.
        local item = function(label, icon, emoji, fn, keepOpen, checked)
            if useTableForm then
                self.addContextMenuItem({ label = indent .. label, icon = icon, callback = fn,
                    keep_open = keepOpen == true, checked = checked })
            else
                local prefix = emoji
                if checked ~= nil then prefix = checked and '☑' or '☐' end
                self.addContextMenuItem(indent .. prefix .. ' ' .. label, fn, keepOpen == true)
            end
        end

        header('Model')
        if hasTough then
            item('HP +1', 'heart-plus', '❤️', hpUp, true)
            item('HP -1', 'heart-minus', '❤️', hpDown, true)
        end
        if hasCaster then
            item('SP +1', 'creation', '🔮', spellTokensUp, true)
            item('SP -1', 'creation-outline', '🔮', spellTokensDown, true)
        end
        -- Closes the menu: cycleMeasuringRadius rebuilds it, which would grey out an open menu.
        item('Measuring (Cycle)', 'ruler', '📏', cycleMeasuringRadius)
        item('Measuring Off', 'close-circle-outline', '📏', measuringOff)

        header('Unit')
        item('Activated', 'lightning-bolt', nil, toggleActivated, false, decodedMemo['isActivated'] == true)
        if isTraditionalSystem(gameSystem) or isQuestSystem(gameSystem) then
            item('Shaken', 'alert', nil, toggleShaken, false, decodedMemo['isShaken'] == true)
        end
        if isSkirmishSystem(gameSystem) then
            item('Stunned', 'alert-circle', nil, toggleStunned, false, decodedMemo['isStunned'] == true)
        end
        item('Select Unit', 'select-group', '🎯', selectAllUnit)
        item('Count Unit', 'counter', '👥', countUnit)

        header('Army')
        item('Deactivate All', 'pause-circle-outline', '⏸', deactivateArmy)
        item('Refresh Spell Tokens', 'refresh', '✨', armyRefreshSpellTokens)
        item('Measuring Off', 'ruler', '📏', measuringOffArmy)

        -- Unit-wide, same as the full panel's Floating UI Visibility row. A missing flag means shown.
        header('Rendering')
        if hasTough then
            item('Floating HP Bar', nil, nil, prototypeToggleUnitFlag('showHpBar'), false, decodedMemo['showHpBar'] ~= false)
        end
        if hasCaster then
            item('Floating SP Bar', nil, nil, prototypeToggleUnitFlag('showSpBar'), false, decodedMemo['showSpBar'] ~= false)
        end
        item('Floating Measuring Bar', nil, nil, prototypeToggleUnitFlag('showMeasuringBar'), false, decodedMemo['showMeasuringBar'] ~= false)
        if hasTough or hasCaster then
            local stats = (hasTough and hasCaster) and 'HP/SP' or (hasTough and 'HP' or 'SP')
            item(stats .. ' in Model Name', nil, nil, prototypeToggleUnitFlag('showStatsInName'), false, decodedMemo['showStatsInName'] ~= false)
        end
        item('Full Config', 'cog', '⚙', toggleActionPanel)
        item('Switch to Submenus', 'file-tree', '📂', toggleArmyMenuStyle)

        self.addContextMenuItem('────────────', noop, true)
    end

    -- Action Panel UI State
    isActionPanelOpen = false

    function closeActionPanel()
        if not isActionPanelOpen then return end
        self.UI.hide('action-panel')
        isActionPanelOpen = false
    end
    -- Alias: called by army mates when another menu opens.
    closeMenuFromExternal = closeActionPanel

    function toggleActionPanel(player, value, id)
        if isActionPanelOpen then
            self.UI.hide('action-panel')
            isActionPanelOpen = false
        else
            -- Close all other menus in the same army before opening this one
            local armyMates = getAllArmyMates()
            for _, armyMate in ipairs(armyMates) do
                if armyMate ~= self then
                    armyMate.call('closeMenuFromExternal')
                end
            end

            self.UI.show('action-panel')
            isActionPanelOpen = true
        end
    end

    -- Until a custom model's mesh has loaded, getBounds() returns TTS's loading
    -- placeholder: about 0.42 tall for every model. Every uiBaseHeight stored
    -- before 2026-12 was that placeholder, whatever the model. onLoad runs right
    -- after the assignment reload, so wait for the mesh, then measure and rebuild.
    local isUiMeasureScheduled = false

    function measureUiTop()
        local modelScale = self.getScale()['y']
        if modelScale == nil or modelScale <= 0 then
            modelScale = 1
        end
        local originY = self.getPosition()['y']
        -- Many mini packs are a base object with the figure attached as a child.
        -- getBounds() only covers the parent's collider (the base); visual bounds
        -- merge every renderer, attached figure included.
        local bounds = self.getBounds()
        local colliderTop = bounds['center']['y'] + (bounds['size']['y'] / 2) - originY
        local worldTop = colliderTop
        local visualTop = nil
        local ok, visual = pcall(function() return self.getVisualBoundsNormalized() end)
        if ok and visual ~= nil and visual['size'] ~= nil and visual['size']['y'] > 0 then
            visualTop = visual['center']['y'] + (visual['size']['y'] / 2) - originY
            if visualTop > worldTop then
                worldTop = visualTop
            end
        end
        local uiTopLocal = worldTop / modelScale
        updateMemo({ uiTopLocal = uiTopLocal, menuHeightOffset = 0 })
        isUiMeasureScheduled = false
        rebuildActionPanelXml()
    end

    function scheduleUiMeasure()
        if isUiMeasureScheduled then
            return
        end
        isUiMeasureScheduled = true
        Wait.condition(
            -- bounds can trail the loading flag by a few frames
            function() Wait.frames(measureUiTop, 10) end,
            function() return not self.loading_custom end,
            20,
            measureUiTop
        )
    end

    function buildActionPanelXml()
        local decodedMemo = JSON.decode(self.memo)
        local gameSystem  = decodedMemo['gameSystem']
        local hasTough    = decodedMemo['originalToughValue'] ~= 0 or usesLegacySkirmishWounds(decodedMemo)
        local hasCaster   = decodedMemo['originalCasterValue'] ~= 0

        -- UI visibility flags. Missing (pre-upgrade models) defaults to true; any
        -- stored value other than `false` (i.e. nil or true) means visible.
        local showHpBar        = decodedMemo['showHpBar']        ~= false
        local showSpBar        = decodedMemo['showSpBar']        ~= false
        local showMeasuringBar = decodedMemo['showMeasuringBar'] ~= false

        local currentTough  = decodedMemo['currentToughValue']  or 0
        local originalTough = decodedMemo['originalToughValue'] or 0
        local currentCaster = decodedMemo['currentCasterValue'] or 0

        local ringColor = decodedMemo['measuringRingColor'] or {1, 1, 1}
        local ringColorHex = string.format("#%02x%02x%02x",
            math.floor(ringColor[1] * 255), math.floor(ringColor[2] * 255), math.floor(ringColor[3] * 255))

        local btnColors    = 'colors="rgba(255,255,255,0.9)|rgba(255,255,255,1)|rgba(200,200,200,1)|rgba(128,128,128,0.5)"'
        local barBtnColors = 'colors="rgba(0,0,0,0.4)|rgba(0,0,0,0.7)|rgba(0,0,0,0.9)|rgba(0,0,0,0.2)"'

        -- XML builder helpers. All close over btnColors / barBtnColors.
        local function btn(onClick, label, fontSize)
            return '<Button onClick="' .. onClick .. '" fontSize="' .. (fontSize or 14) .. '" ' .. btnColors .. '>' .. label .. '</Button>'
        end
        local function section(title, innerXml)
            return '<Panel color="rgba(0,0,0,0.85)" padding="10">' ..
                '<VerticalLayout spacing="5" childForceExpandHeight="false">' ..
                    '<Text fontSize="16" fontStyle="Bold" color="#FFFFFF">' .. title .. '</Text>' ..
                    innerXml ..
                '</VerticalLayout>' ..
            '</Panel>'
        end
        local function column(title, buttons, width)
            width = width or 110
            return '<VerticalLayout spacing="5" minWidth="' .. width .. '" preferredWidth="' .. width .. '">' ..
                '<Text fontSize="16" fontStyle="Bold" color="#FFFFFF">' .. title .. '</Text>' ..
                buttons ..
            '</VerticalLayout>'
        end
        -- Progress-bar style: outer Panel's colour is the border frame. Inside,
        -- a HorizontalLayout with padding=2 exposes 2px of that colour around a
        -- row of two Panels — fill (in `color`) sized to current/max, and empty
        -- (dark) filling the remainder. A second HorizontalLayout sibling holds
        -- the interactive buttons + text on top.
        local function statBar(color, label, onDown, onUp, current, max)
            local innerW = 172   -- bar is 176 wide; 2px padding each side
            local fillW = 0
            if max > 0 then
                fillW = math.max(0, math.min(innerW, math.floor(innerW * current / max)))
            end
            local emptyW = innerW - fillW
            return '<Panel color="' .. color .. '" minHeight="24" preferredHeight="24">' ..
                '<HorizontalLayout spacing="0" padding="2" childForceExpandWidth="false" childForceExpandHeight="true">' ..
                    '<Panel color="' .. color .. '" minWidth="' .. fillW .. '" preferredWidth="' .. fillW .. '" />' ..
                    '<Panel color="rgba(0,0,0,0.7)" minWidth="' .. emptyW .. '" preferredWidth="' .. emptyW .. '" />' ..
                '</HorizontalLayout>' ..
                '<HorizontalLayout spacing="0" padding="0" childForceExpandWidth="false" childAlignment="MiddleCenter">' ..
                    '<Button minWidth="24" preferredWidth="24" height="24" onClick="' .. onDown .. '" fontSize="18" fontStyle="Bold" textColor="#FFFFFF" ' .. barBtnColors .. '>-</Button>' ..
                    '<Text minWidth="80" preferredWidth="80" fontSize="16" fontStyle="Bold" color="#FFFFFF">' .. label .. '</Text>' ..
                    '<Button minWidth="24" preferredWidth="24" height="24" onClick="' .. onUp .. '" fontSize="18" fontStyle="Bold" textColor="#FFFFFF" ' .. barBtnColors .. '>+</Button>' ..
                '</HorizontalLayout>' ..
            '</Panel>'
        end

        -- Model column (conditional on stats)
        local modelButtons = ""
        if hasTough  then modelButtons = modelButtons .. btn('hpUp', 'HP +') .. btn('hpDown', 'HP -') end
        if hasCaster then modelButtons = modelButtons .. btn('spellTokensUp', 'SP +') .. btn('spellTokensDown', 'SP -') end
        modelButtons = modelButtons .. btn('cycleMeasuringRadius', 'Measuring') .. btn('measuringOff', 'Measuring Off', 12)

        -- Unit column (conditional on game system)
        local unitButtons = btn('toggleActivated', 'Activated')
        if isSkirmishSystem(gameSystem)    then unitButtons = unitButtons .. btn('toggleStunned', 'Stunned') end
        if isTraditionalSystem(gameSystem) or isQuestSystem(gameSystem) then unitButtons = unitButtons .. btn('toggleShaken', 'Shaken') end
        unitButtons = unitButtons .. btn('selectAllUnit', 'Select All') .. btn('countUnit', 'Count')

        -- Army column
        local armyButtons = btn('measuringOffArmy', 'Measuring Off', 12) ..
            btn('deactivateArmy', 'Deactivate') ..
            btn('armyRefreshSpellTokens', 'Refresh Spells', 12)

        -- Positions + rotations. See CLAUDE/tts-lua-api-learnings.md for the axis
        -- rules (negative Z = up for position; yaw is Z on the outer wrapper to
        -- compose cleanly with the X=90/Y=180 billboard).
        -- Object UI lives in the model's local space. TTS multiplies UI positions
        -- and sizes by the model's scale, and hangs the UI from the model's origin,
        -- not its base. So: measure the model's top relative to its origin in local
        -- units, divide the fixed gaps by scale, and counter-scale the panels so
        -- they're the same size on every model. Uses scale Y for all three axes;
        -- non-uniformly scaled models will still look a bit off.
        -- getBounds() changes whenever the model is tilted, so measure once
        -- (assignment reloads the model upright) and keep it in the memo.
        -- uiBaseHeight (before 2026-12) was the loading placeholder's height
        -- (see scheduleUiMeasure), double-counted scale and ignored the origin.
        -- Players nudged menuHeightOffset to make up for that, so measuring also
        -- resets the nudge. Until the measurement lands, draw from the origin.
        local modelScale = self.getScale()['y']
        if modelScale == nil or modelScale <= 0 then
            modelScale = 1
        end
        local uiScale        = 1 / modelScale
        local uiTopLocal     = decodedMemo['uiTopLocal']
        local heightOffset   = decodedMemo['menuHeightOffset']   or 0
        if uiTopLocal == nil then
            uiTopLocal = 0
            heightOffset = 0
            scheduleUiMeasure()
        end
        -- Stat bars: HP/SP gated on unit stat + user toggle; measuring only when
        -- radius > 0 AND its toggle is on.
        local showHp        = hasTough and showHpBar
        local showSp        = hasCaster and showSpBar
        local showMeasuring = (measuringCircle.radius > 0) and showMeasuringBar
        local barCount      = (showHp and 1 or 0) + (showSp and 1 or 0) + (showMeasuring and 1 or 0)
        local panelHeight   = 0
        if barCount > 0 then
            panelHeight = (barCount * 26) + ((barCount - 1) * 4) + 4  -- 26 per bar + spacing + padding
        end

        -- Panels are centred on their position, so stack them by their heights:
        -- a small gap above the model's head, the bars, another gap, then the
        -- menu (760 tall) above the bars. Gaps are in scale-1 UI units. The old
        -- fixed 130 / 530 offsets were tuned while the measured height was TTS's
        -- loading placeholder, and put everything far too high once it wasn't.
        local HEAD_GAP       = 15
        local MENU_GAP       = 10
        local MENU_HEIGHT    = 760
        local rotationOffset = decodedMemo['menuRotationOffset'] or 0
        local statBarsZ      = -((uiTopLocal * 100) + ((HEAD_GAP + (panelHeight / 2) + heightOffset) * uiScale))
        local actionPanelZ   = -((uiTopLocal * 100) + ((HEAD_GAP + panelHeight + MENU_GAP + (MENU_HEIGHT / 2) + heightOffset) * uiScale))
        local uiScaleAttr    = ' scale="' .. string.format('%.4f %.4f %.4f', uiScale, uiScale, uiScale) .. '"'
        local menuRotation   = "90 180 0"
        local yawRotation    = "0 0 " .. rotationOffset

        local statBarsXml = ""
        if showHp or showSp or showMeasuring then
            local barContents = ""
            if showHp then
                -- Legacy skirmish (no rulesVersion in memo): max = tough + 5.
                -- 3.6+ skirmish and traditional: max = original tough.
                local maxWounds = usesLegacySkirmishWounds(decodedMemo) and (originalTough + 5) or originalTough
                barContents = barContents .. statBar('#e74c3c', 'HP: ' .. currentTough .. '/' .. maxWounds, 'hpDown', 'hpUp', currentTough, maxWounds)
            end
            if showSp then
                barContents = barContents .. statBar('#3498db', 'SP: ' .. currentCaster .. '/6', 'spellTokensDown', 'spellTokensUp', currentCaster, 6)
            end
            if showMeasuring then
                -- Transparent background, ring-coloured text.
                barContents = barContents .. '<Panel color="rgba(0,0,0,0)" minHeight="24" preferredHeight="24">' ..
                    '<Text fontSize="16" fontStyle="Bold" color="' .. ringColorHex .. '">Measuring ' .. measuringCircle.radius .. "''" .. '</Text>' ..
                '</Panel>'
            end

            -- Same outer-yaw / inner-billboard split as the action panel.
            statBarsXml = '<Panel id="stat-bars-panel" position="0 0 ' .. statBarsZ .. '" rotation="' .. yawRotation .. '"' .. uiScaleAttr .. ' width="180" height="' .. panelHeight .. '">' ..
                '<Panel rotation="' .. menuRotation .. '" width="180" height="' .. panelHeight .. '">' ..
                    '<VerticalLayout spacing="4" padding="2" childAlignment="MiddleCenter" childForceExpandHeight="false">' ..
                        barContents ..
                    '</VerticalLayout>' ..
                '</Panel>' ..
            '</Panel>'
        end

        -- UI Toggles: two columns — per-model flags on the left, unit-wide on
        -- the right. Actual on/off state lives in memo and is evaluated at
        -- click time; the buttons themselves don't reflect current state.
        local modelToggleBtns = ""
        local unitToggleBtns  = ""
        if hasTough then
            modelToggleBtns = modelToggleBtns .. btn('toggleHpBarModel', 'HP Bar')
            unitToggleBtns  = unitToggleBtns  .. btn('toggleHpBar',      'HP Bar')
        end
        if hasCaster then
            modelToggleBtns = modelToggleBtns .. btn('toggleSpBarModel', 'SP Bar')
            unitToggleBtns  = unitToggleBtns  .. btn('toggleSpBar',      'SP Bar')
        end
        modelToggleBtns = modelToggleBtns .. btn('toggleMeasuringBarModel', 'Measure Distance Indicator', 12)
        unitToggleBtns  = unitToggleBtns  .. btn('toggleMeasuringBar',      'Measure Distance Indicator', 12)

        local uiTogglesXml = section('Floating UI Visibility',
            '<HorizontalLayout spacing="10" childForceExpandWidth="false">' ..
                column('Model', modelToggleBtns, 170) ..
                column('Unit',  unitToggleBtns,  170) ..
            '</HorizontalLayout>')

        -- Colour picker row: one HorizontalLayout of 32x32 buttons, one per
        -- palette entry's named variant. `idPrefix` is prepended to build ids
        -- like `ring-color-red-light` / `highlight-color-blue-dark`, which the
        -- onClick handlers parse back via paletteLookup.
        local function colorPickerRow(idPrefix, onClick, variantKey)
            local btns = ""
            for _, p in ipairs(PALETTE) do
                local v = (variantKey == 'dark') and p.dark or p.light
                btns = btns .. '<Button id="' .. idPrefix .. '-' .. p.name .. '-' .. variantKey .. '" onClick="' .. onClick .. '" minWidth="32" preferredWidth="32" height="32" color="' .. v.hex .. '"></Button>'
            end
            return '<HorizontalLayout spacing="10" childForceExpandWidth="false" childAlignment="MiddleCenter">' .. btns .. '</HorizontalLayout>'
        end

        local ringColourXml = section('Measuring Ring Colour',
            colorPickerRow('ring-color', 'setRingColor', 'light') ..
            colorPickerRow('ring-color', 'setRingColor', 'dark'))

        -- Unit Highlight: same palette, plus a Clear Highlight button.
        local highlightXml = section('Unit Highlight',
            colorPickerRow('highlight-color', 'setHighlightColor', 'light') ..
            colorPickerRow('highlight-color', 'setHighlightColor', 'dark') ..
            '<HorizontalLayout spacing="10" childForceExpandWidth="true">' ..
                btn('clearUnitHighlight', 'Clear Highlight') ..
            '</HorizontalLayout>')

        -- Floating-UI position row — shunts / rotates the whole billboard stack.
        local uiConfigXml = section('Model Floating UI Position',
            '<HorizontalLayout spacing="10" childForceExpandWidth="true">' ..
                btn('moveMenuUp', '▲ Up') .. btn('moveMenuDown', '▼ Down') ..
                btn('rotateMenuLeft', '↺ Left') .. btn('rotateMenuRight', '↻ Right') ..
            '</HorizontalLayout>')

        return '<Defaults><Button fontSize="14" fontStyle="Bold" /></Defaults>' ..
            statBarsXml ..
            '<Panel id="action-panel" position="0 0 ' .. actionPanelZ .. '" rotation="' .. yawRotation .. '"' .. uiScaleAttr .. ' active="false" width="380" height="' .. MENU_HEIGHT .. '">' ..
                '<Panel rotation="' .. menuRotation .. '" width="380" height="' .. MENU_HEIGHT .. '">' ..
                    '<VerticalLayout spacing="5" padding="10" childForceExpandHeight="false" childForceExpandWidth="false">' ..
                        '<Panel color="rgba(0,0,0,0.85)" padding="10">' ..
                            '<HorizontalLayout spacing="10" childForceExpandWidth="false">' ..
                                column('Model', modelButtons) ..
                                column('Unit',  unitButtons) ..
                                column('Army',  armyButtons) ..
                            '</HorizontalLayout>' ..
                        '</Panel>' ..
                        ringColourXml .. highlightXml .. uiTogglesXml .. uiConfigXml ..
                    '</VerticalLayout>' ..
                    '<Button onClick="closeActionPanel" width="28" height="28" fontSize="14" fontStyle="Bold" textColor="#FFFFFF" color="#e74c3c" rectAlignment="UpperRight" offsetXY="-15 -15">X</Button>' ..
                '</Panel>' ..
            '</Panel>'
    end

    function rebuildActionPanelXml()
        -- PROTOTYPE: every HP/SP change (menu, hotkeys, bar buttons, full panel, army
        -- refresh) ends here, so this keeps the stats in the name current.
        if CONTEXT_MENU_PROTOTYPE then rebuildName() end
        local wasOpen = isActionPanelOpen
        local xml = buildActionPanelXml()
        self.UI.setXml(xml)
        isActionPanelOpen = false

        -- Restore open state if panel was open before rebuild
        if wasOpen then
            Wait.frames(function()
                self.UI.show('action-panel')
                isActionPanelOpen = true
            end, 1)
        end
    end
]]


function calculateFontSize(totalModels, startingValue, decreaseAmount)
    -- Use a formula to calculate y based on the value of x
    return startingValue - (decreaseAmount * (totalModels - 1));
end

local function BuildModelCard(modelDefinition, unitIndex, modelIndex, totalModelsInThisUnit)
    return string.format([[
        <Button id="%s-%s" onClick="Global/beginAssignment" colors="#2c3e50|#34495e|#1f2d3a|#2c3e50">
            <VerticalLayout childForceExpandHeight="false" height="200" padding="20" spacing="20">
                <Text fontSize="%s" fontStyle="bold" color="#FFFFFF">%s</Text>
                <Text fontSize="%s" color="#d0d7de" fontStyle="italic">Loadout: %s</Text>
            </VerticalLayout>
        </Button>
    ]], unitIndex, modelIndex, calculateFontSize(totalModelsInThisUnit, GLOBAL_FONT_SCALING.name_base, GLOBAL_FONT_SCALING.name_decrease), modelDefinition['name']:gsub("%&", "<![CDATA[&]]>"), calculateFontSize(totalModelsInThisUnit, GLOBAL_FONT_SCALING.loadout_base, GLOBAL_FONT_SCALING.loadout_decrease), modelDefinition['loadoutCSV']:gsub("%&", "<![CDATA[&]]>"))
end

local function BuildUnitLayout(unitDefinition, unitIndex)
    local thisUnitsModelCardsXml = ''
    local totalModelsInThisUnit = tablelength(unitDefinition['modelDefinitions'])
    for index, modelDefinition in pairs(unitDefinition['modelDefinitions']) do
        thisUnitsModelCardsXml = thisUnitsModelCardsXml .. BuildModelCard(modelDefinition, unitIndex, index, totalModelsInThisUnit)
    end

    return string.format([[
        <VerticalLayout
        childForceExpandHeight="false"
          height="100"
          spacing="10">
          <Text
              fontSize="30"
              color="#FFFFFF"
              fontStyle="bold"
          >Unit: %s</Text>
          
            <HorizontalLayout
              spacing="40">
                %s
            </HorizontalLayout>
        </VerticalLayout>
        
    ]], unitDefinition['name']:gsub("%&", "<![CDATA[&]]>"), thisUnitsModelCardsXml)
end

local function BuildLayout(cardsXml, totalUnitCount)
    return string.format([[
        <Panel width="600" height="3500" position="-450,-1700,-1000">
        <VerticalScrollView scrollSensitivity="40" width="700" height="3500">
            <VerticalLayout
                width="600" 
                height="%s"
                spacing="40"
                padding="0 0 40 40"
            >%s</VerticalLayout>
            </VerticalScrollView>
        </Panel>
    ]], totalUnitCount * 350, cardsXml)
end


function cancelCurrentAssigning()
    nameOfModelAssigning = nil;
    nameToAssign = nil;
    descriptionToAssign = nil;
    unitIdToAssign = nil;
    originalToughValueToAssign = nil;
    originalCasterValueToAssign = nil;
    unitColorToAssign = nil;
    pickedUpObjectToAssign = nil;
end

-- insane that this isn't in the Lua standard library???
function tablelength(T)
    local count = 0
    for _ in pairs(T) do
        count = count + 1
    end
    return count
end

function string:split(inSplitPattern, outResults)
    if not outResults then
        outResults = {}
    end
    local theStart = 1
    local theSplitStart, theSplitEnd = string.find(self, inSplitPattern, theStart)
    while theSplitStart do
        table.insert(outResults, string.sub(self, theStart, theSplitStart - 1))
        theStart = theSplitEnd + 1
        theSplitStart, theSplitEnd = string.find(self, inSplitPattern, theStart)
    end
    table.insert(outResults, string.sub(self, theStart))
    return outResults
end

function onExternalCommand(input)
    print('VSCode: ' .. input)
end

function onTextInputChange(_, v)
    oprAfToTtsLink = v
    -- Without the write-back TTS can keep the field's original text, so the value read on Submit goes stale
    UI.setAttribute('opr-af-to-tts-share-link', 'text', v)
    UI.setAttribute('opr-af-to-tts-share-link-hint', 'active', (v == nil or v == '') and 'true' or 'false')
end

function noop()
end

function onLoad(save_state)
    UI.setXml(GLOBAL_UI_XML)
end

-- TTS runs Lua on MoonSharp, whose pattern matcher throws "pattern too complex" on backtracking patterns
-- such as `^%s*(.-)%s*$`. The string helpers below scan characters and use plain finds only.
local SHARE_LINK_MARKER = "save-list?listId="

local function isWhitespaceChar(c)
    return c == " " or c == "\t" or c == "\r" or c == "\n"
end

local function trim(s)
    local first, last = 1, #s
    while first <= last and isWhitespaceChar(s:sub(first, first)) do
        first = first + 1
    end
    while last >= first and isWhitespaceChar(s:sub(last, last)) do
        last = last - 1
    end
    return s:sub(first, last)
end

-- The whitespace-delimited token around the share-link marker, if that token is an http(s) URL
local function extractShareLink(message)
    local markerStart = message:find(SHARE_LINK_MARKER, 1, true)
    if markerStart == nil then
        return nil
    end
    local first, last = markerStart, markerStart
    while first > 1 and not isWhitespaceChar(message:sub(first - 1, first - 1)) do
        first = first - 1
    end
    while last < #message and not isWhitespaceChar(message:sub(last + 1, last + 1)) do
        last = last + 1
    end
    local token = message:sub(first, last)
    if token:sub(1, 7) == "http://" or token:sub(1, 8) == "https://" then
        return token
    end
    return nil
end

-- Plain-text replace, for the same MoonSharp reason
local function removeAll(s, needle)
    local parts = {}
    local from = 1
    while true do
        local i, j = s:find(needle, from, true)
        if i == nil then
            break
        end
        table.insert(parts, s:sub(from, i - 1))
        from = j + 1
    end
    table.insert(parts, s:sub(from))
    return table.concat(parts)
end

local function stripSmallText(s)
    return removeAll(removeAll(s, "[sup]"), "[/sup]")
end

-- Shared by the Submit button and chat import
function importFromLink(link)
    if link == nil or trim(link) == "" then
        broadcastToAll("Paste your share link into the box first, then hit Submit", ERROR_RED)
        return
    end

    if not link:find(SHARE_LINK_MARKER, 1, true) then
        broadcastToAll(NOT_A_SHARE_LINK_ERROR, ERROR_RED)
        return
    end

    link = trim(link)
    oprAfToTtsLink = link
    UI.hide("main-panel")
    broadcastToAll("Fetching your army list...")
    WebRequest.get(link, handleResponse)
end

function onSubmit()
    importFromLink(oprAfToTtsLink)
end

-- Ctrl+V into the InputField is unreliable in TTS v2, but pasting into chat works
function onChat(message, sender)
    if message == nil or not message:find(SHARE_LINK_MARKER, 1, true) then
        return
    end

    local link = extractShareLink(message)
    if link == nil then
        broadcastToAll(NOT_A_SHARE_LINK_ERROR, ERROR_RED)
        return
    end

    importFromLink(link)
end

function onCloseInput()
    UI.hide("main-panel")
end

function sendRequest(data)
    -- Perform the request
    WebRequest.get(oprAfToTtsLink, handleResponse)
end

function beginAssignment(player, _, id)
    local idxs = id:split("-")
    local unitIndex = tonumber(idxs[1]);
    local modelIndex = tonumber(idxs[2]);

    nameOfModelAssigning = army[unitIndex]['modelDefinitions'][modelIndex]['name']
    nameToAssign = army[unitIndex]['modelDefinitions'][modelIndex]['ttsNameOutput']
    descriptionToAssign = army[unitIndex]['modelDefinitions'][modelIndex]['ttsDescriptionOutput']
    unitIdToAssign = army[unitIndex]['unitId']
    originalToughValueToAssign = army[unitIndex]['modelDefinitions'][modelIndex]['originalToughValue']
    originalCasterValueToAssign = army[unitIndex]['modelDefinitions'][modelIndex]['originalCasterValue']

    -- Assign a consistent color for this unit (same color for all models in the unit)
    if unitColorAssignments[unitIdToAssign] == nil then
        unitColorIndexCounter = unitColorIndexCounter + 1
        local colorIndex = ((unitColorIndexCounter - 1) % #UNIT_COLORS) + 1
        unitColorAssignments[unitIdToAssign] = UNIT_COLORS[colorIndex]
    end
    unitColorToAssign = unitColorAssignments[unitIdToAssign]

    broadcastToAll("Assigning '" .. nameOfModelAssigning .. "'")
end

function assignNameAndDescriptionToObjects( object )
    local players = Player.getPlayers();
    local player = players[1];

    local selectedObjects

    if (object ~= nil) then
        selectedObjects = { object }
    else
        selectedObjects = player.getSelectedObjects();
    end

    -- TTS v2 draws [sup] tiny with big line gaps. Lists saved before the web app stopped emitting it still carry
    -- the tags, so strip them here.
    local cleanName = stripSmallText(nameToAssign)
    local cleanDescription = stripSmallText(descriptionToAssign)

    for _, target in ipairs(selectedObjects) do
        target.setName(cleanName)
        target.setDescription(cleanDescription)
        target.setLuaScript(perModelCode);
        -- clear out existing tags
        target.setTags({});

        -- set the new tags
        target.addTag('OPRAFTTS_unit_id_' .. unitIdToAssign)
        target.addTag('OPRAFTTS_army_id_' .. armyId)

        -- Calculate starting HP based on game system
        -- Legacy skirmish (list saved without rulesVersion, pre-3.6): max HP = tough + 5
        -- 3.6+ skirmish and traditional systems: max HP = originalToughValue
        -- Same rule as usesLegacySkirmishWounds in perModelCode
        local startingHP = originalToughValueToAssign
        if (gameSystemToAssign == 'aofs' or gameSystemToAssign == 'gff') and rulesVersionToAssign == nil then
            startingHP = originalToughValueToAssign + 5
        end

        target.memo = JSON.encode({
            isActivated = false,
            isShaken = false,
            isWavering = false,
            isStunned = false,
            gameSystem = gameSystemToAssign,
            rulesVersion = rulesVersionToAssign, -- nil drops the key, which reads back as legacy
            unitId = unitIdToAssign,
            armyId = armyId,
            unitName = nameOfModelAssigning,
            nameToAssign = cleanName, -- rebuildName in perModelCode sets the name from this on every rebuild
            originalToughValue = originalToughValueToAssign,
            originalCasterValue = originalCasterValueToAssign,
            currentToughValue = startingHP,
            currentCasterValue = originalCasterValueToAssign,
            armyNameToAssign = armyNameToAssign,
            unitColor = unitColorToAssign,
            showHpBar = true,
            showSpBar = true,
            showMeasuringBar = true,
            measuringRingColor = {1, 1, 1},
            unitHighlightColor = false,
        })
        target.setRotation({0, 180, 0});
        target.reload();  -- Reload to trigger onLoad() which sets up the action panel UI
    end

    broadcastToAll("Assigned '" .. nameOfModelAssigning .. "' to " .. tablelength(selectedObjects) .. " objects!", {0, 1, 0})
end

-- Exposed for per-model `onScriptingButtonDown` handlers to defer their hover
-- hotkeys while assignment-mode keys 1/2 are active. `Global.call('isAssigning')`
-- returns nil in a map where the mod isn't loaded (function missing = falsy),
-- so library-saved models degrade to unconditional hotkey dispatch cleanly.
function isAssigning()
    return nameOfModelAssigning ~= nil
end

function onScriptingButtonDown(index, player_color)
    -- scripting key 1 is assign to selected objects
    if (index == 1) then
        if nameToAssign == nil then
            return
        end
        if descriptionToAssign == nil then
            return
        end
        assignNameAndDescriptionToObjects();
        cancelCurrentAssigning();
    end

    -- scripting key 2 is cancel assigning
    if (index == 2 and nameOfModelAssigning ~= nil) then
        broadcastToAll("Stopped assigning '" .. nameOfModelAssigning .. "'")
        cancelCurrentAssigning();
    end
end

function click_func()

end



-- Pickup assignment waits for the drop. Assigning calls reload(), which destroys and respawns the
-- object; doing that while the player still held it switched their tool to the Line (measuring) tool.
function onObjectPickUp(player_color, picked_up_object)
    if nameToAssign == nil then
        return
    end
    if descriptionToAssign == nil then
        return
    end
    -- Dragging a selection fires one pickup per object; only the first one is assigned, as before.
    -- A held object deleted before its drop leaves a destroyed reference, which mustn't block the next pickup.
    if pickedUpObjectToAssign ~= nil and not pickedUpObjectToAssign.isDestroyed() then
        return
    end

    pickedUpObjectToAssign = picked_up_object
end

function onObjectDrop(player_color, dropped_object)
    if pickedUpObjectToAssign == nil or dropped_object ~= pickedUpObjectToAssign then
        return
    end

    assignNameAndDescriptionToObjects(dropped_object);

    cancelCurrentAssigning();
end

function createCards(unitsDefinitions)
    local cardsAnchor = getObjectFromGUID(notecardGuid)
    army = unitsDefinitions
    local cardsXml = ''
    local totalUnitCount = tablelength(army)
    for unitIndex, unitDefinition in pairs(unitsDefinitions) do
        cardsXml = cardsXml .. BuildUnitLayout(unitDefinition, unitIndex)
    end
    cardsAnchor.UI.setXml(BuildLayout(cardsXml, totalUnitCount))
end

local function isValidJson(jsonString)
    -- First, check if the string is not nil or empty
    if not jsonString or jsonString:match("^%s*$") then
        return false
    end

    -- Use pcall to catch any errors during JSON decoding
    local success, result = pcall(function()
        return JSON.decode(jsonString)
    end)

    -- Return true if decoding was successful
    return success
end

function handleResponse(response)
    if response.is_error then
        broadcastToAll("Couldn't get the list from the server! Please re-load and try again", ERROR_RED)
        return
    end

    if not isValidJson(response.text) then
        broadcastToAll("Data from the server is not structured data - are you sure you copied the right URL? Please double check your URL and try again", ERROR_RED)
        return
    end

    local data = JSON.decode(response.text)

    armyId = data['listId'];
    gameSystemToAssign = data['listJson']['gameSystem'];
    -- overwritten on every load, so an old list loaded after a new one goes back to nil
    rulesVersionToAssign = data['listJson']['rulesVersion'];
    armyNameToAssign = data['listJson']['listName'];

    local units = {}
    for _, unitDefinition in ipairs(data['listJson']['units']) do
        local unit = {
            name = unitDefinition['name'],
            modelDefinitions = unitDefinition['modelDefinitions'],
            unitId = unitDefinition['unitId'],
        }
        table.insert(units, unit)
    end
    createCards(units)
end