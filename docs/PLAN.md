# Moonlight+ plan

## Milestone 1 (v0.1): installs, types, scrolls
1. Rebrand + unsigned IPA pipeline + Release + SideStore source. **(done when CI is green and the source is live)**
2. `MLPTextInputProxy`: a hidden `UITextView` owns the soft keyboard. Committed text → `LiSendUtf8TextEvent` (any language, layout-independent). Backspace/Enter/Tab/arrows/Esc → real key events. Handles autocorrect replacement, predictive text, dictation, paste, marked text (IME), floating/split keyboard. Settings: autocorrect and auto-capitalization off/on.
3. Opening the keyboard: toolbar button, 3-finger tap (finger count configurable); hardware keyboard keeps working.
4. Accessory bar: sticky Ctrl/Alt/Shift/Win (tap = once, double-tap = lock), Esc, Tab, arrows, Del, Home/End, PgUp/PgDn, F1-F12, shortcut chips (editable).
5. Auto-pan the stream so the typing area stays above the keyboard.
6. Two-finger scroll in **every** touch mode, high-res events, momentum, speed slider, natural/reversed toggle.
7. Gesture cheat sheet on first launch plus a "?" button.

## Milestone 2: touch engine
Gesture state machine with XCTest coverage. Direct / Trackpad / Native Windows touch modes, zoom + loupe, Apple Pencil (pressure, tilt, hover), hardware input polish, haptics, tunable thresholds, gesture remapping.

## Milestone 3: in-stream UI
Floating toolbar, live settings sheet, Stage Manager / Split View / external display, PiP, auto-reconnect, Arabic + English UI with RTL.

## Milestone 4: host side
Sunshine tuning (backup first, `docs/HOST.md` rollback notes), virtual display (Sunshine + VDD vs Apollo: user decides), Host Helper tray app (clipboard, power, volume, files, URLs, apps), Wake-on-LAN end to end, lock-screen typing.

## Milestone 5: polish
URL actions + App Intents in the main app, quick actions, per-app profiles, log export, input-debug overlay, extra ideas for approval.

## Risks
| Risk | Mitigation |
|---|---|
| GitHub won't assign macOS runners to this new account | Builds moved to Codemagic (`codemagic.yaml`, DECISIONS D8); `build.yml` kept as a manual backup |
| Codemagic free minutes are limited | API-triggered builds only, 30-min cap, batch fixes per build |
| No local compiler: every ObjC change needs a CI round trip | Small commits, read logs through the Codemagic API, keep logic in testable pure classes |
| Free Apple ID: 7-day signing, 3 active apps / 10 App IDs per week | One target, no extensions; SideStore auto-refresh |
| Native touch needs host support | Feature-detect with `LI_FF_PEN_TOUCH_EVENTS`; grey out otherwise |
| Coexistence | Separate bundle ID → separate container and pairing cert; re-check every milestone |
