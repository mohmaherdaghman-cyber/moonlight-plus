# Moonlight+ architecture

## Upstream map (moonlight-ios, the parts we touch)

| Area | Files |
|---|---|
| Stream view, touch dispatch, soft keyboard, scroll from mouse/trackpad | `Limelight/Input/StreamView.m` |
| Touch modes | `Limelight/Input/RelativeTouchHandler.m` (trackpad), `Limelight/Input/AbsoluteTouchHandler.m` (absolute mouse) |
| Key translation (UIKey → Windows VK) | `Limelight/Input/KeyboardSupport.m` |
| Hidden keyboard field | `Limelight/Input/KeyboardInputField.m` |
| On-screen game controls | `Limelight/Input/OnScreenControls.m` |
| Game controllers, mouse/trackpad scroll | `Limelight/Input/ControllerSupport.m` |
| Stream view controller | `Limelight/ViewControllers/StreamFrameViewController.m` |
| Settings | `Limelight/Database/TemporarySettings.m`, `DataManager.m`, `Limelight/ViewControllers/SettingsViewController.m`, Core Data model |
| Pairing identity | `Limelight/Crypto/CryptoManager.m` (NSUserDefaults, app container) |
| Stream protocol | `moonlight-common/moonlight-common-c/src/Limelight.h` |

## Moonlight+ layout (new code lives in new files)

```
Limelight/Plus/
  Keyboard/   MLPTextInputProxy      UITextView/UIKeyInput owner of the soft keyboard; diffs text → UTF-8 / key events
              MLPKeyboardAccessoryBar sticky modifiers, special keys, F-keys, editable shortcut chips
  Scroll/     MLPScrollEngine        pure logic: deltas → high-res scroll units, momentum decay, natural/reversed
  Gestures/   MLPGestureEngine       pure state machine (no UIKit), unit-tested (Milestone 2)
  UI/         MLPCheatSheetView      gesture cheat sheet overlay
              MLPToolbar             floating toolbar (Milestone 3)
  MLPSettings                        Moonlight+ settings in NSUserDefaults (prefix "mlp.")
```

Logic classes take plain values (points, timestamps) and output commands, so XCTest can drive them on the simulator. UIKit adapters translate `UITouch` / `UIGestureRecognizer` into engine inputs and engine outputs into `LiSend*` calls on a background queue.

## Upstream files modified (keep this list current for merges)

| File | Why |
|---|---|
| `Moonlight.xcodeproj/project.pbxproj` | iOS bundle ID, new source files |
| `Limelight/Limelight-Info.plist` | Display name, URL scheme, local-network string |
| `Limelight/Images.xcassets/AppIcon.appiconset/*` | New icon |
| `.github/workflows/ci.yml` | Removed (builds run on Codemagic, `codemagic.yaml`; `build.yml` is a manual backup) |
| `Limelight/Input/StreamView.h/.m` | Creates the keyboard proxy, N-finger keyboard toggle, overlay buttons, keyboard auto-pan (all in a `#pragma mark - Moonlight+` block, iOS only) |
| `Limelight/Input/AbsoluteTouchHandler.m` | Two-finger scroll + two-finger tap right click, deferred left press |
| `Limelight/Input/RelativeTouchHandler.m` | Two-finger scroll goes through `MLPScrollEngine` (horizontal + momentum) |
| `Limelight/ViewControllers/StreamFrameViewController.m` | Installs/lays out overlay; zoom-pan only when zoomed in |

Files under `Limelight/Plus/` are added to the iOS target only by `tools/add_plus_files.py` logic (see commit history); the tvOS target is untouched.

## Build and release

- `tools/preflight.sh` (one command, `bash tools/preflight.sh`) compiles and links the whole iOS app on the PC in about 10 s. It runs in WSL with xtool's iOS SDK and uses the same settings as the Xcode archive. Errors, warnings in Moonlight+ code, link errors and broken project/resource files fail it. See DECISIONS D9.
  - `tools/preflight.py` is the checker; `tools/xcodeproj.py` reads targets, files and build settings from `project.pbxproj`.
  - Dependencies (`moonlight-apple-deps.zip`, `OpenSSL.xcframework.zip`) are pinned by SHA-256 and cached in `~/.cache/moonlight-plus-preflight`.
- `tools/codemagic.sh` starts and follows Codemagic builds through the API:
  - `build [--dry-run] [BRANCH]` runs the pre-flight first and refuses to start a build if it fails. It also refuses if the checkout has uncommitted changes or is not what `origin` has, so the pre-flight always checks exactly what Codemagic builds. Then it validates `codemagic.yaml`, makes sure no build is already queued, triggers and watches.
  - `watch ID` shows step times and, on failure, the error lines of the failed step (log tail saved under `~/.cache/moonlight-plus-codemagic/`).
  - `status`, `cancel ID`, `download ID` (artifacts, with SHA-256).
- `codemagic.yaml` (workflow `ios-unsigned`, Mac mini M2): unsigned IPA artifact `Moonlight-plus.ipa`. It is started only through the Codemagic API (`tools/codemagic.sh build`), never on push (see DECISIONS D8).
- `tools/release.sh VERSION IPA`, run on the PC, does three things:
  - creates GitHub Release `vVERSION` with the IPA and notes from `docs/releases/vVERSION.md`;
  - rebuilds the SideStore source with `tools/make_source.py`;
  - publishes it on the `gh-pages` branch (GitHub Pages).
- `.github/workflows/build.yml` is the same build on GitHub `macos-15`. It is manual only and kept as a backup.
