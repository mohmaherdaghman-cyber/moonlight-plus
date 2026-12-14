# Moonlight+ decisions

Moonlight+ is a fork of [moonlight-ios](https://github.com/moonlight-stream/moonlight-ios) (GPL-3.0). All upstream credits and the license are kept.

## D1. Base: upstream moonlight-ios, not VoidLink (ex Moonlight-ZWM)

Recon (2026-12-14):

| Candidate | State | Notes |
|---|---|---|
| moonlight-stream/moonlight-ios `master` @ 002c6a0 | active (pushed 2026-12-11) | ~5k lines in `Limelight/Input` + stream VC. Clean, small, easy to merge. |
| TrueZhuangJia/moonlight-ios-NativeMultiTouchPassthrough (redirects to The-Fried-Fish/VoidLink-previously-moonlight-zwm), branch `Integration` @ 201ecd7 | active (pushed 2026-12-13) | Renamed to VoidLink, 170 source files, heavy divergence (own widgets, radial menus, rumblers, mic, motion). |

Decision: **upstream as the base**, and port selected ideas (and, where it saves time, code with credit) from VoidLink. Rebasing on VoidLink would inherit a large surface we don't need, make upstream merges hard, and bring its own branding/IDs that we'd have to strip.

VoidLink files worth studying/porting (credit in file headers if code is ported):
`NativeTouchHandler.m`, `PureNativeTouchHandler.m`, `NativeTouchPointer.m` (native multi-touch passthrough), `InertialScroller.swift`, `CursorInertia.swift` (momentum), `IMEHelper.swift`, `InputAccessoryBar.swift` (soft keyboard), `PencilHandler.swift`, `PressureCurve.swift`, `TrackpadTouchHandler.swift`.

## D2. Identity and coexistence with the original Moonlight

- Bundle ID `com.mohmaherdaghman-cyber.moonlightplus`, display name `Moonlight+`, recolored purple/gold icon with a "+" badge, URL scheme `moonlightplus://`.
- Upstream stores the client certificate, key and settings in `NSUserDefaults.standardUserDefaults` and Core Data in the app container (`CryptoManager.m`, `TemporarySettings.m`, `AppDelegate.m`). There are no entitlements, keychain access groups or App Groups. So a different bundle ID automatically gives Moonlight+ its **own pairing identity** and settings. It pairs with Sunshine as a new client, and the original app's pairing is never touched.
- Works inside LiveContainer for the same reason (everything is container-relative).
- The tvOS target keeps the upstream bundle ID; we never build or ship it.

## D3. Build without a Mac

`xcodebuild archive` with code signing disabled, zip `Payload/` → unsigned `.ipa`. SideStore re-signs it with the free Apple ID. The build runs on Codemagic (see D8). Releases and the SideStore source are published from the PC with `tools/release.sh`:
`https://mohmaherdaghman-cyber.github.io/moonlight-plus/source.json` (GitHub Pages, `gh-pages` branch).
Upstream `ci.yml` was removed (it targets a runner label we don't have and builds tvOS).

## D4. Why the two pain points happen in upstream (root causes from source)

- **No scrolling in touchscreen mode:** `AbsoluteTouchHandler.m` returns early whenever `[[event allTouches] count] > 1`, so two-finger gestures do nothing. Scrolling exists only in `RelativeTouchHandler.m` (trackpad mode), with no momentum.
- **Soft-keyboard typing is unreliable:** `StreamView.m` drives the keyboard through a hidden `UITextField` that is reset to a sentinel `"0"` after each change. This breaks with autocorrect replacements, predictive text, marked text (IME), dictation and paste. ASCII characters are sent as virtual-key events, so they depend on the Windows keyboard layout (typing English while Windows is on Arabic gives Arabic letters). The keyboard only opens with a hidden 3-finger tap.
- Upstream iOS never calls `LiSendTouchEvent`. Its "touchscreen" mode is absolute *mouse*, so there's no real Windows touch yet. Pen events (`LiSendPenEvent`) are already used for Apple Pencil.

## D5. Stream API available (moonlight-common-c `Limelight.h`, read from source)

`LiSendUtf8TextEvent`, `LiSendKeyboardEvent2` (with flags), `LiSendHighResScrollEvent` / `LiSendHighResHScrollEvent` (120 = one notch), `LiSendScrollEvent` / `LiSendHScrollEvent`, `LiSendTouchEvent` (hover/down/up/move/cancel/cancel-all, pointer ID, pressure, contact area, orientation), `LiSendPenEvent` (pen/eraser, buttons, pressure, rotation, tilt), `LiSendMousePositionEvent`, `LiSendMouseMoveAsMousePositionEvent`, `LiGetHostFeatureFlags()` with `LI_FF_PEN_TOUCH_EVENTS` (host supports touch/pen) and `LI_FF_CONTROLLER_TOUCH_EVENTS`.

## D6. Host

Sunshine `v2026.914.233613` (latest stable; the repo is now `SunshineStream/Sunshine`), service `SunshineService`, config `C:\Program Files\Sunshine\config\sunshine.conf` (only `gamepad_driver = all` set), NVENC HEVC in use, desktop 1920x1080, PC on wired Ethernet (Realtek GbE).
Apollo (`ClassicOldSong/Apollo`): last release v0.4.6 (2025-07), last push 2026-05. Much less active than Sunshine. The virtual-display decision is deferred to Milestone 4 and needs the user's approval.

## D7. Target device

iPad Pro 12.9" (M2), iPadOS 27.0.1: ProMotion 120 Hz, Apple Pencil hover, Stage Manager and PiP are all available. Native resolution 2732x2048.

## D8. iOS builds move from GitHub Actions to Codemagic (2026-12-14)

**What happened on GitHub Actions.** The account `mohmaherdaghman-cyber` was created on 2026-12-05. On this new account, GitHub never assigned an Apple Silicon macOS runner (`macos-latest`, `macos-15`, `macos-26`, `xcode-27`). Each job ended with "not acquired by Runner of type hosted" or sat in the queue. `macos-26-intel` ran once, then stopped being assigned too. Diagnosis:
- The repo is public and Actions is enabled with all actions allowed.
- `ubuntu-latest` jobs start at once.
- A minimal job on the standard `macos-15` label, running only `sw_vers && xcodebuild -version`, waited 628 s without a runner and was cancelled.

So the cause is macOS runner assignment for this account, not a label typo or the repo's settings.

**Decision.** Official builds run on Codemagic:
- Machine and toolchain: the free `mac_mini_m2` machine, `xcode: latest` (stable; Xcode 27.2 / iOS 27.2 SDK on 2026-12-14).
- Config: `codemagic.yaml`, workflow `ios-unsigned`, max 30 min.
- Triggers: there is no `triggering` section, so nothing builds on push or PR. Builds start only through the Codemagic REST API (`POST /api/v3/apps/{app_id}/builds`), to save the free monthly minutes.
- No cache: there is no SPM/CocoaPods, the only dependency is one prebuilt zip, and an archive does not reuse DerivedData reliably.
- No GitHub token is stored in Codemagic. The IPA is downloaded through the Codemagic API to the PC, and `tools/release.sh` creates the GitHub Release and republishes the SideStore source there.
- The Codemagic API token is kept only in the PC's user environment variable `CM_API_TOKEN`, never in the repo.

**Backup.** `.github/workflows/build.yml` is kept on `runs-on: macos-15` with `workflow_dispatch` only, so it never queues by itself. Run it by hand if GitHub starts assigning macOS runners to this account.

## Idea sources (filled in as features land)

| Feature | Inspired by |
|---|---|
| Keyboard accessory bar with sticky modifiers and shortcut chips | Jump Desktop, VoidLink `InputAccessoryBar` |
| Two-finger momentum scroll | iOS native scrolling, VoidLink `InertialScroller` |
| Touch vs. mouse-pointer modes | Microsoft Windows App, Jump Desktop "Fluid touch" |
| Native multi-touch passthrough | VoidLink/ZWM, moonlight-qt |
| First-run gesture cheat sheet | Splashtop, Screens |
