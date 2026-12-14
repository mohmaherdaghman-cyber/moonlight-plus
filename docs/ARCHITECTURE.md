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
| `.github/workflows/ci.yml` | Removed (replaced by `build.yml`) |
| `Limelight/Input/StreamView.h/.m` | Creates the keyboard proxy, N-finger keyboard toggle, overlay buttons, keyboard auto-pan (all in a `#pragma mark - Moonlight+` block, iOS only) |
| `Limelight/Input/AbsoluteTouchHandler.m` | Two-finger scroll + two-finger tap right click, deferred left press |
| `Limelight/Input/RelativeTouchHandler.m` | Two-finger scroll goes through `MLPScrollEngine` (horizontal + momentum) |
| `Limelight/ViewControllers/StreamFrameViewController.m` | Installs/lays out overlay; zoom-pan only when zoomed in |

Files under `Limelight/Plus/` are added to the iOS target only by `tools/add_plus_files.py` logic (see commit history); the tvOS target is untouched.

## Build and release

`.github/workflows/build.yml`: push to `main` → unsigned IPA artifact; tag `vX.Y.Z` → GitHub Release with the IPA plus the SideStore source on GitHub Pages (`.github/scripts/make_source.py`). Release notes are read from `docs/releases/vX.Y.Z.md`.
