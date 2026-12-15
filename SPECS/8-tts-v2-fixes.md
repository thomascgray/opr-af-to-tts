# 8-tts-v2-fixes: Fix the mod for Tabletop Simulator v2

**Source**: none (user report in session, three screenshots, 2026-12-15)

## What and why
Tabletop Simulator v2 changed how XML UI and tooltips render, and the mod broke in three places a player hits in order: pasting the share link, reading the unit cards, and reading an assigned model's tooltip. This spec fixes all three so a player can import a list and read it in TTS v2 without retrying or squinting.

## Requirements from the source
User's report, verbatim:

> when i open the mod and get the screen [Image #1] when i hit ctrl v, it doesn't paste. however, i tried it over and over, and then it _did_ work

> once it DID work, the cards are all hard to read, can we improve them? [Image #2]

> then once THATS done and i've managed to apply it to a model, the text is now super hard to read [Image #3]

Screenshot observations:
- Image 1: the paste panel's title sits above the panel, the X button floats away from the corner, and the layout no longer matches the absolute `position` values. Chat shows `Data from the server is not structured data - are you sure you copied the right URL? Please double check your URL and try again`, so at least one submit sent a non-URL or partial value.
- Image 2: model cards render dark grey text (`#2f3640`) on a dark grey button. The button's default background changed in v2. Unit headings (white) are readable.
- Image 3: rule definitions are wrapped in `[sup]`, which v2 renders small with large line spacing. Weapon and rule names (coloured, normal size) are readable.

## Requirements

Paste panel (Global Lua)
1. The paste panel's XML lives in `tts_lua_code/mod.lua` as a Global string constant `GLOBAL_UI_XML`. Global `onLoad` applies it with `UI.setXml(GLOBAL_UI_XML)`. The workshop save's own `XmlUI` field is emptied when the user republishes, so `mod.lua` is the only copy.
2. `main-panel` keeps its id, `allowDragging="true"`, `returnToOriginalPositionWhenReleased="false"`, and dark translucent background. Its children are laid out with a `VerticalLayout` (no absolute `position` on children), so the title, InputField and Submit render inside the panel in TTS v2.
3. The X close button is anchored with `rectAlignment="UpperRight"` and an `offsetXY` inside the panel, same pattern as the action panel's X (`mod.lua` ~839).
4. The title text reads `Paste in your OPR AF → TTS shareable link URL and hit submit`, followed by a second, smaller line: `If the game asks you to allow HTTP requests, please accept. That's how the mod fetches your army list from opr.tomg.cool.` (2026-12-15: replaced the "Ctrl+V not working?" chat hint.)
5. The InputField keeps `id="opr-af-to-tts-share-link"`, `onValueChanged="onTextInputChange"`, `lineType="SingleLine"`. The current placeholder text shows in grey (`#7f8c8d`, italic) as a Text laid over the field (`opr-af-to-tts-share-link-hint`, `raycastTarget="false"`), hidden by `onTextInputChange` while the field has text.
5a. The InputField sets every colour explicitly rather than relying on v2 defaults: `textColor="#FFFFFF"`, `colors="#1f2d3a|#2c3e50|#2c3e50|#1f2d3a"` (normal, highlight, pressed, disabled background), `caretColor="#FFFFFF"`, `selectionColor="rgba(52,152,219,0.6)"`, `fontSize="16"`. Typed and pasted text must be visible as white on dark slate.
5b. Every other text element in the panel sets its colour explicitly: title and hint `Text` use `color`, the Submit and X `Button`s use `textColor="#FFFFFF"` and a `colors` attribute. Submit uses `colors="#2c3e50|#34495e|#1f2d3a|#2c3e50"`; X keeps its red (`#e74c3c`).
6. `onTextInputChange(_, v)` stores `v` in `oprAfToTtsLink` and writes it back with `UI.setAttribute('opr-af-to-tts-share-link', 'text', v)`.
7. A shared Global function `importFromLink(link)` does validation and the request. `onSubmit()` calls `importFromLink(oprAfToTtsLink)`.
8. `importFromLink` with nil or whitespace-only input sends no request and broadcasts `Paste your share link into the box first, then hit Submit` in `ERROR_RED`. `main-panel` stays open.
9. `importFromLink` with input that does not contain `save-list?listId=` sends no request and broadcasts `That doesn't look like an OPR AF to TTS share link. It should contain save-list?listId=` in `ERROR_RED`. `main-panel` stays open.
10. On valid input, `importFromLink` trims surrounding whitespace, sets `oprAfToTtsLink` to the trimmed link, hides `main-panel`, broadcasts `Fetching your army list...`, then calls `WebRequest.get(link, handleResponse)`.
11. `ERROR_RED` is defined as a Global constant `{1, 0.3, 0.3}` near the other constants at the top of `mod.lua`. It is referenced today but never defined, so existing errors print in the default colour.

Chat import (Global Lua): removed 2026-12-15. Paste into the field works in TTS v2 once the colours are explicit, so the user dropped the chat path. Requirements 12-14 are withdrawn.
12. Withdrawn: Global defines `onChat(message, sender)`. When `message` contains `save-list?listId=`, it takes the whitespace-delimited token around the first occurrence and, if the token starts with `http://` or `https://`, calls `importFromLink` with it. No Lua patterns with quantifiers: TTS's MoonSharp throws `pattern too complex` on them (found in hand test, 2026-12-15).
13. Withdrawn: Chat messages without `save-list?listId=` are ignored. `onChat` returns nothing, so the message still shows in chat.
14. Withdrawn: A chat message containing `save-list?listId=` but no `http(s)://` URL token broadcasts the requirement 9 error.

Unit cards (Global Lua, `BuildModelCard` / `BuildUnitLayout`)
15. Model card buttons set `colors="#2c3e50|#34495e|#1f2d3a|#2c3e50"` (normal, highlight, pressed, disabled).
16. Model name text is `#FFFFFF`, bold. Loadout text is `#d0d7de`, italic. Font sizes still come from `calculateFontSize` with `GLOBAL_FONT_SCALING`.
17. Unit heading text reads `Unit: <unit name>` instead of `Ut: <unit name>`.

Model tooltip
18. Mod: `assignNameAndDescriptionToObjects` strips every `[sup]` and `[/sup]` from the description before `target.setDescription`, so lists saved before this change render at normal size. The name is stripped the same way, both for `target.setName` and for the memo's `nameToAssign`.
19. Web app: `initialTtsOutputConfig.disableSmallText` defaults to `true` in `src/state.ts`, so new lists are saved without `[sup]`. The "Disable small text" checkbox stays, so a user can turn small text back on.
20. The 54-char hard wrap (`insertLineBreaksIntoString`) is unchanged.

Floating UI height and size (`perModelCode`, `buildActionPanelXml`). Added 2026-12-15 from player feedback: "sometimes the health/mana bar is very high/low and the toggleable menu can go inside models where it is difficult to use"
21. The model's top is measured once as `uiTopLocal = (top - position.y) / scale.y`, in local units, and stored in the memo under `uiTopLocal`. `top` is the higher of `getBounds()` top and `getVisualBoundsNormalized()` top (`center.y + size.y / 2`), because many minis are a base with the figure attached as a child, and `getBounds()` covers only the base.
22. Panels stack by their heights above the model's top, in scale-1 UI units divided by scale.y: stat bars Z = `-((uiTopLocal * 100) + (15 + barsHeight / 2 + menuHeightOffset) / scale.y)`; action panel Z = `-((uiTopLocal * 100) + (15 + barsHeight + 10 + 760 / 2 + menuHeightOffset) / scale.y)`. `barsHeight` is the stat-bar panel's height (0 when no bars show). The old fixed 130 / 530 offsets were tuned against the ~0.42 loading-placeholder height and put the UI far too high once the real height was measured (hand test 4, 2026-12-15).
23. The outer `stat-bars-panel` and `action-panel` set `scale` to `1/scale.y` on all three axes, so the bars and menu look the same size on every model.
24. A model with no `uiTopLocal` in its memo (every model assigned before this change, and every new assignment) measures after its custom mesh has loaded (`self.loading_custom` false, then 10 frames, 20 s timeout), stores `uiTopLocal`, resets `menuHeightOffset` to 0 and rebuilds its UI. Until then the UI draws from the model's origin. Measuring during `onLoad` returns TTS's loading placeholder: every `uiBaseHeight` in the 2026-12-15 autosave was ≈0.4233 whatever the model.
25. The old `uiBaseHeight` memo key is no longer read.

## Out of scope
- Non-uniformly scaled models. Requirements 21-23 use scale Y for every axis.
- Other TTS v2 breakage not in the three screenshots (stat bars, action panel, measuring rings, highlights), apart from requirements 21-25. Image 3 shows the HP bar rendering correctly. Raise separately if found.
- Models already assigned in saved games keep their old description. Re-assigning fixes them.
- Republishing the workshop item, including clearing its Global UI tab. The user does this by hand.
- Fixing TTS's own Ctrl+V handling. Lua cannot change it.
- Line-wrap tuning. If normal-size text wraps badly against the hard breaks, that is a follow-up.

## Technical notes
Repo: `C:\Programming\opr-af-to-tts` (single repo).

Global XML UI
- Not in the repo today. Current copy is the `XmlUI` field of `C:\Users\ATOM\Documents\My Games\Tabletop Simulator\Mods\Workshop\2969610810.json` (save dated 2026-11-06). Read it with `node -e "console.log(require('<path>').XmlUI)"`.
- Current shape: `main-panel` Panel 500x300, `padding="30"`, X Button at `position="380 120"`, title Text at `position="70 50"`, `InputField id="opr-af-to-tts-share-link"` at `position="-55 0"`, Submit Button at `position="-160 -100"`. Every child uses absolute `position`, which is what v2 renders differently. The InputField sets no text colour, which is the likely reason typed text is invisible in v2.
- Moving it into Lua: Global `onLoad(save_state)` (~965) is empty today, so `UI.setXml` there is the only Global UI setup. `GLOBAL_UI_XML` is Global-scope Lua, not inside `perModelCode`, so a `[[...]]` long string is fine (the XML has no `]]`). The `→` in the title is UTF-8 and TTS reads `mod.lua` as UTF-8; keep it.
- `UI.setXml` builds the UI on a later frame. Nothing calls `UI.hide('main-panel')` during `onLoad`, so no `Wait.frames` is needed. If one is added later, see the `Wait.frames` note in `CLAUDE/tts-lua-api-learnings.md`.
- Risk: if v2 still draws no text in the InputField after 5a, chat import (requirements 12-14) is the working path, and the hint line tells players so. Record the result of the hand test in the task doc. Outcome: text renders and Ctrl+V works, so chat import and the hint line were removed.

Global Lua in `tts_lua_code/mod.lua`
- Constants at the top (~lines 1-30): `notecardGuid`, `GLOBAL_FONT_SCALING`. Add `ERROR_RED` here.
- `onTextInputChange(_, v)` ~958, `onSubmit()` ~968, `sendRequest` ~977 (unused duplicate of the request, leave it), `handleResponse` ~1140.
- `BuildModelCard` ~866, `BuildUnitLayout` ~877 (`Ut: %s` at ~893), `BuildLayout` ~904, `createCards` ~1114.
- `assignNameAndDescriptionToObjects` ~1005 calls `target.setName(nameToAssign)` and `target.setDescription(descriptionToAssign)`.
- Button colour pattern to copy: `btnColors` at ~651 uses `colors="normal|highlight|pressed|disabled"`.
- X button pattern to copy: ~839, `rectAlignment="UpperRight" offsetXY="-15 -15"`.
- Lua patterns: `-` and `?` are magic, so escape as `%-` and `%?`. Strip `[sup]` with `s:gsub("%[/?sup%]", "")`.
- `gsub` returns two values. Wrap in parentheses `(s:gsub(...))` when passing it as the last argument to a function, as `BuildModelCard` already relies on implicitly.

Web app
- `src/state.ts:15` `disableSmallText: false`.
- `src/state.test.ts` "resetState restores initial values" (~116) sets `disableSmallText = true` then expects `false` after reset. Flip it: set `false`, expect `true`.
- `src/utils.test.ts` "generateUnitOutput snapshots" uses the default config, so `src/__snapshots__/utils.test.ts.snap` loses its `[sup]` tags. Regenerate with `npx vitest run -u` and check the diff only removes `[sup]`/`[/sup]`.
- `stripSmallText` in `src/tts-output/generate-unit-output.ts:399` already does the removal; no change there.

Why Ctrl+V is flaky
I found no TTS v2 release notes or bug reports that explain it. TTS binds Ctrl+V to its own object paste, and Steam bug reports describe paste into TTS text fields working only on retry. A Steam guide on InputField sync says a field's value is only reliable when `onValueChanged` writes it back with `UI.setAttribute`. The spec hardens what Lua controls (requirements 6-10) and adds chat import, which avoids the InputField.

Checks
- `npm run lua:check` after Lua changes. Behaviour needs a hand test in TTS v2.
- `npm run build` and `npm test` after web-app changes.

## Open questions
None.

## Implementation guide

1. **Move the Global XML into `mod.lua`.** Extract `XmlUI` from the workshop JSON (command above) and add it near the top of `mod.lua` as `GLOBAL_UI_XML = [[ ... ]]`, unchanged. In Global `onLoad`, call `UI.setXml(GLOBAL_UI_XML)`. Run `npm run lua:check`. Keeping this step separate keeps the rewrite diff readable.
2. **Rewrite `GLOBAL_UI_XML`.** Keep `main-panel` attributes from requirement 2. Inside it: the X Button anchored per requirement 3, then a `VerticalLayout` (`childForceExpandHeight="false"`, `spacing="15"`, padding inside the panel) holding the title Text (16, bold, `#FFFFFF`), the hint Text (12, `#d0d7de`), the InputField (requirements 5 and 5a, `preferredHeight="40"`), and the Submit Button (requirement 5b, `preferredHeight="50"`, fixed width via a nested `HorizontalLayout` or `preferredWidth`). No `position` attributes on children.
3. **Lua constants.** Add `ERROR_RED = {1, 0.3, 0.3}` near `GLOBAL_FONT_SCALING`. Make it a Global (non-local) so `handleResponse` sees it.
4. **Lua paste handling.** Update `onTextInputChange` (requirement 6). Add `importFromLink(link)` above `onSubmit` with the checks in requirements 8-10 in that order. Make `onSubmit` call it.
5. **Lua chat import.** Add `onChat(message, sender)` per requirements 12-14, calling `importFromLink`. (Withdrawn 2026-12-15.)
6. **Lua cards.** In `BuildModelCard` add the `colors` attribute (requirement 15) and change text colours (requirement 16). In `BuildUnitLayout` change `Ut: %s` to `Unit: %s`.
7. **Lua tooltip.** In `assignNameAndDescriptionToObjects`, strip `[sup]`/`[/sup]` from `nameToAssign` and `descriptionToAssign` into locals (`cleanName`, `cleanDescription`) at the top of the function. Use them for `setName`, `setDescription` and the memo's `nameToAssign` field. The memo field matters because `rebuildName` in `perModelCode` (~543-550) calls `self.setName(decodedMemo['nameToAssign'])` on every rebuild.
8. Run `npm run lua:check`.
9. **Web app.** `src/state.ts` default `disableSmallText: true`. Update `src/state.test.ts` per technical notes. Run `npx vitest run -u`, review the snapshot diff, then `npm run build` and `npm test`.
10. **Hand test in TTS v2** (user): paste `mod.lua` into Modding > Scripting > Global Lua, clear the Global UI tab, save and reload, then run acceptance criteria 1-9.
11. Update `CLAUDE/mod-context.md`: the paste panel XML is `GLOBAL_UI_XML` in `mod.lua` applied in Global `onLoad` (the workshop `XmlUI` is empty), `importFromLink`, `onChat` import, `[sup]` stripping at assignment.

## Acceptance criteria
1. In TTS v2, the paste panel's title, hint, input, Submit and X all render inside the panel, and the panel can still be dragged.
1a. Text typed or pasted into the input shows as white on a dark background, with a visible caret.
1b. With the workshop save's Global UI tab empty, loading the mod still shows the paste panel, because `mod.lua` sets it.
2. Submit with an empty box shows `Paste your share link into the box first, then hit Submit` in red, sends no request, and the panel stays open.
3. Submit with `hello` shows `That doesn't look like an OPR AF to TTS share link. It should contain save-list?listId=` in red, sends no request, and the panel stays open.
4. Submit with a valid share link shows `Fetching your army list...`, hides the panel and builds the unit cards.
5. Withdrawn 2026-12-15 (chat import removed): Typing a valid share link into TTS chat imports the list the same way, with the panel open or closed.
6. Unit cards show `Unit: <name>` headings, and model cards show white names and light grey loadouts on a dark slate card that lightens on hover.
7. Assigning a model from a list saved before this change gives a tooltip with no small text.
8. A list saved from the web app after this change has no `[sup]` in its output with default settings, and ticking off "Disable small text" brings it back.
9. On a model at scale 0.5, a model at scale 1 and a model at scale 2, the HP bar sits just above the model's head and the menu opens above it, and both look the same size on all three.
10. A model assigned before this change, with a Menu Up/Down nudge, moves to the correct height after reload, and its nudge is cleared.

---
*Ready for implementation: `/task 8-tts-v2-fixes`*
