# 8-tts-v2-fixes

**Status**: In Progress
**Spec**: ./SPECS/8-tts-v2-fixes.md

## Overview
Fix the mod for TTS v2: paste panel (layout, explicit colours, validation, chat import, XML moved into mod.lua), readable unit cards, and tooltips without `[sup]` small text.

## Repos
- `.` - `tts_lua_code/mod.lua` (Global UI, paste, cards, assignment), `src/state.ts` + tests (disableSmallText default)

## Context
- Old Global XML came from `XmlUI` in `C:\Users\ATOM\Documents\My Games\Tabletop Simulator\Mods\Workshop\2969610810.json`.
- `npm run lua:check` parses mod.lua and perModelCode. Behaviour needs a hand test in TTS v2.

## Decisions
- 2026-12-15: Moved the XML into `mod.lua` and rewrote it in one go rather than the spec's two separate steps. Nothing is committed between steps, so a split gains nothing. Deviates from the guide's ordering only.
- 2026-12-15: The X button sets `colors="#e74c3c|#ff6b5b|#c0392b|#e74c3c"` (red with lighter hover, darker press). The spec only said "keeps its red".
- 2026-12-15: Panel widened from 500 to 560 so the placeholder URL fits on one line at fontSize 16. Top padding is 45 so the title clears the X.
- 2026-12-15: `importFromLink` checks for `save-list?listId=` before trimming. Trimming can't add or remove that substring, so the order doesn't matter.
- 2026-12-15: Snapshot diff is large because `[sup]` output moved from the "default config" entries to the "disableSmallText flipped" entries. Checked by script: `[sup]` now appears only in the 8 flipped entries.

- 2026-12-15: Hand test 1 hit `Lua Error <onSubmit>: pattern too complex` at the trim `link:match("^%s*(.-)%s*$")`. TTS runs MoonSharp, not stock Lua. Replaced every new pattern (trim, blank check, chat URL extraction, `[sup]` gsub) with char scans and plain `find` helpers: `trim`, `extractShareLink`, `removeAll`, `stripSmallText` above `importFromLink`. Spec requirement 12 reworded to match. Helpers checked under Lua 5.4 (wasmoon) with 11 cases; MoonSharp itself still needs the hand test.

- 2026-12-15: Player feedback (bars too high/low, menu inside models) added as requirements 21-25. Cause from reading the code: `getBounds()` world height × 100 was used as a local-space UI offset, so scale was counted twice, and the model's origin was assumed to be at its base. No saved models were available to confirm numbers. User chose: same task, counter-scale UI size, reset old `menuHeightOffset`.
- 2026-12-15: Fixed gaps (130 / 530) and the nudge are divided by scale so they're the same world distance on every model. Not in the user's question, but needed so counter-scaled panels sit the same visual gap above the head.

- 2026-12-15: Hand test 2: bars were the same size on 3 differently scaled Tyranids (counter-scale works) but sat at about the same world height on all of them. The autosave showed every old-version model with `uiBaseHeight` ≈0.4233 (tanks, bikers, infantry alike): `getBounds()` in `onLoad` after `reload()` measures TTS's loading placeholder, not the custom mesh. That was the main bug all along. Measurement moved to `scheduleUiMeasure`/`measureUiTop` (wait on `self.loading_custom`, then 10 frames), and requirement 24 reworded. Models assigned with the previous iteration have a bad `uiTopLocal` stored; that build never shipped, so the fix is to re-assign them rather than add a migration.

- 2026-12-15: Hand test 3: still wrong. Autosave showed `uiTopLocal` 0.339 on the Tyranid at scale 0.5, 1 and 2.25 (scale maths is right) but also 0.3396 on the Ork. Both minis are a base object with the figure attached as a `ChildObjects` child; `getBounds()` covers only the parent's collider, i.e. the base. `measureUiTop` now takes the higher of the collider top and `getVisualBoundsNormalized()` top (merged renderers, wrapped in `pcall`). Whether visual bounds include the attached figure is not confirmed by the docs. A TEMP `print('[UI measure] ...')` in `measureUiTop` logs both values for the next hand test. **Remove it before finishing.**

- 2026-12-15: Hand test 4: bars now follow each model, but sit far too high. Debug print: Tyranid scale 1 `colliderTop=0.255 visualTop=2.814`; scale 3.2 `colliderTop=0.815 visualTop=9.005` (both exactly ×3.2, so scale handling is right and visual bounds include the attached figure). Cause: the fixed 130 / 530 gaps were tuned while the measured height was the ~0.42 placeholder. Replaced with height-based stacking (`HEAD_GAP` 15, bars, `MENU_GAP` 10, `MENU_HEIGHT` 760); spec requirement 22 reworded. Stored `uiTopLocal` values are now correct, so a reload is enough; no re-assign needed.

- 2026-12-15: Hand test 5: user confirmed floating UI heights "working loads better". TEMP `[UI measure]` print removed. Committed and pushed to `tts-v2-fixes` at the user's request.

## Hand test notes (TTS v2)
- Not fixed, same cause: per-model `onLoad` reads `getBoundsNormalized()` into `modelSizeX/Y` (status and measuring circles) before the mesh loads. Separate follow-up if circles look wrongly sized on fresh assignments.
- Floating UI: test a model at scale 0.5, 1 and 2 (Gizmo/Scale tool), plus your Tyranid. If every model is now wrong by the same factor, Object UI doesn't scale with the object the way I assumed; revert requirement 23 and drop the `/ scale` on the gaps.
- Hand test 1 (2026-12-15): panel layout, colours and typed/pasted text all render correctly. Submit then errored (fixed above).
- Watch whether `UI.setAttribute(... 'text', v)` on every keystroke moves the caret or drops characters. If it does, drop the write-back. Submit reads `oprAfToTtsLink`, not the field.
- Empty the TTS editor's `Global.-1.xml` (in `%TEMP%\TabletopSimulator\Tabletop Simulator Lua\`) before Save & Play. As of 2026-12-15 it still holds the old panel XML, and the editor pushes it into the save's Global UI. Leave the file there with no content; the editor recreates it on Get Scripts.
- After a failed fetch the panel stays hidden (unchanged behaviour). Chat import works for a retry.

## Blockers
None

## TODO
- [x] 1. The paste panel's XML lives in `tts_lua_code/mod.lua` as a Global string constant `GLOBAL_UI_XML`. Global `onLoad` applies it with `UI.setXml(GLOBAL_UI_XML)`. The workshop save's own `XmlUI` field is emptied when the user republishes, so `mod.lua` is the only copy.
- [x] 2. `main-panel` keeps its id, `allowDragging="true"`, `returnToOriginalPositionWhenReleased="false"`, and dark translucent background. Its children are laid out with a `VerticalLayout` (no absolute `position` on children), so the title, InputField and Submit render inside the panel in TTS v2.
- [x] 3. The X close button is anchored with `rectAlignment="UpperRight"` and an `offsetXY` inside the panel, same pattern as the action panel's X (`mod.lua` ~839).
- [x] 4. The title text reads `Paste in your OPR AF → TTS shareable link URL and hit submit`, followed by a second, smaller line: `Ctrl+V not working? Paste the link into chat instead.`
- [x] 5. The InputField keeps `id="opr-af-to-tts-share-link"`, `onValueChanged="onTextInputChange"`, `lineType="SingleLine"` and the current placeholder.
- [x] 5a. The InputField sets every colour explicitly rather than relying on v2 defaults: `textColor="#FFFFFF"`, `colors="#1f2d3a|#2c3e50|#2c3e50|#1f2d3a"` (normal, highlight, pressed, disabled background), `caretColor="#FFFFFF"`, `selectionColor="rgba(52,152,219,0.6)"`, `fontSize="16"`. Typed and pasted text must be visible as white on dark slate.
- [x] 5b. Every other text element in the panel sets its colour explicitly: title and hint `Text` use `color`, the Submit and X `Button`s use `textColor="#FFFFFF"` and a `colors` attribute. Submit uses `colors="#2c3e50|#34495e|#1f2d3a|#2c3e50"`; X keeps its red (`#e74c3c`).
- [x] 6. `onTextInputChange(_, v)` stores `v` in `oprAfToTtsLink` and writes it back with `UI.setAttribute('opr-af-to-tts-share-link', 'text', v)`.
- [x] 7. A shared Global function `importFromLink(link)` does validation and the request. `onSubmit()` calls `importFromLink(oprAfToTtsLink)`.
- [x] 8. `importFromLink` with nil or whitespace-only input sends no request and broadcasts `Paste your share link into the box first, then hit Submit` in `ERROR_RED`. `main-panel` stays open.
- [x] 9. `importFromLink` with input that does not contain `save-list?listId=` sends no request and broadcasts `That doesn't look like an OPR AF to TTS share link. It should contain save-list?listId=` in `ERROR_RED`. `main-panel` stays open.
- [x] 10. On valid input, `importFromLink` trims surrounding whitespace, sets `oprAfToTtsLink` to the trimmed link, hides `main-panel`, broadcasts `Fetching your army list...`, then calls `WebRequest.get(link, handleResponse)`.
- [x] 11. `ERROR_RED` is defined as a Global constant `{1, 0.3, 0.3}` near the other constants at the top of `mod.lua`. It is referenced today but never defined, so existing errors print in the default colour.
- [x] 12. Global defines `onChat(message, sender)`. When `message` contains `save-list?listId=`, it extracts the first whitespace-delimited token matching `https?://%S*save%-list%?listId=%S+` and calls `importFromLink` with it.
- [x] 13. Chat messages without `save-list?listId=` are ignored. `onChat` returns nothing, so the message still shows in chat.
- [x] 14. A chat message containing `save-list?listId=` but no `http(s)://` URL token broadcasts the requirement 9 error.
- [x] 15. Model card buttons set `colors="#2c3e50|#34495e|#1f2d3a|#2c3e50"` (normal, highlight, pressed, disabled).
- [x] 16. Model name text is `#FFFFFF`, bold. Loadout text is `#d0d7de`, italic. Font sizes still come from `calculateFontSize` with `GLOBAL_FONT_SCALING`.
- [x] 17. Unit heading text reads `Unit: <unit name>` instead of `Ut: <unit name>`.
- [x] 18. Mod: `assignNameAndDescriptionToObjects` strips every `[sup]` and `[/sup]` from the description before `target.setDescription`, so lists saved before this change render at normal size. The name is stripped the same way, both for `target.setName` and for the memo's `nameToAssign`.
- [x] 19. Web app: `initialTtsOutputConfig.disableSmallText` defaults to `true` in `src/state.ts`, so new lists are saved without `[sup]`. The "Disable small text" checkbox stays, so a user can turn small text back on.
- [x] 20. The 54-char hard wrap (`insertLineBreaksIntoString`) is unchanged.
- [x] 21. The model's top is measured once as `uiTopLocal = (bounds.center.y + bounds.size.y / 2 - position.y) / scale.y`, in local units, and stored in the memo under `uiTopLocal`.
- [x] 22. Stat bars Z = `-((uiTopLocal * 100) + (130 + menuHeightOffset) / scale.y)`; action panel Z = `-((uiTopLocal * 100) + (530 + menuHeightOffset) / scale.y)`. A scale-1 model whose origin is at its base gets the same position as before.
- [x] 23. The outer `stat-bars-panel` and `action-panel` set `scale` to `1/scale.y` on all three axes, so the bars and menu look the same size on every model.
- [x] 24. A model with no `uiTopLocal` in its memo (every model assigned before this change, and every new assignment) measures on its next UI build and resets `menuHeightOffset` to 0.
- [x] 25. The old `uiBaseHeight` memo key is no longer read.

## Work log
- 2026-12-15: `tts_lua_code/mod.lua`: `ERROR_RED`, `GLOBAL_UI_XML`, Global `onLoad`, `onTextInputChange` write-back, `importFromLink`, `onChat`, card colours, `Unit:` heading, `[sup]` stripping in `assignNameAndDescriptionToObjects`.
- 2026-12-15: `src/state.ts` `disableSmallText: true`; `src/state.test.ts` reset test flipped; `src/__snapshots__/utils.test.ts.snap` regenerated.
- 2026-12-15: `CLAUDE/mod-context.md`: panel XML location, `importFromLink`/`onChat`, `[sup]` stripping.
- 2026-12-15: `npm run lua:check` ok, `npm run build` ok, `npm test` 229 passed. Waiting on TTS v2 hand test.
- 2026-12-15: `mod.lua`: MoonSharp-safe string helpers (`trim`, `extractShareLink`, `removeAll`, `stripSmallText`); `buildActionPanelXml` in `perModelCode` uses `uiTopLocal` + counter-scale. `lua:check` ok. Spec reqs 21-25 + ACs 9-10, `CLAUDE/mod-context.md`, `CLAUDE/tts-lua-api-learnings.md` updated.
