# DuoPad: notes for coding agents

Read `README.md` first for what the product is and how the pieces fit.

## State

- `Packages/DuoPadKit` is tested (44 tests, `swift test`). Treat its wire protocol as stable: `Apps/Mac` and `Apps/iOS` must keep speaking the same messages.
- `Apps/iOS/Sources` and `Apps/Mac/Sources` have only been syntax-checked on Linux. They have never been compiled by Xcode, so expect type errors on the first build.
- The hinge APIs in `Apps/iOS/Sources/HingeReader.swift` (`onHingeChange`, `ArrangementView`, `arrangementViewStyle`) were written from public articles about the iOS 27.1 SDK. If the real signatures differ, follow the SDK.

## First task: get both apps building

```sh
xcodebuild -version                      # needs Xcode 27.1 or later
brew install xcodegen                    # if missing
xcodegen                                 # writes DuoPad.xcodeproj (not committed)
(cd Packages/DuoPadKit && swift test)
xcodebuild -scheme DuoPadMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme DuoPad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcrun simctl list devicetypes | grep -i duo
```

Fix compile errors with the smallest change that keeps behaviour. Work on the branch `fix/first-xcode-build`, not on `main`.

Then run it: start `DuoPadMac`, open 페어링… from the menu bar icon, copy the pairing link, run `DuoPad` in the iPhone Duo simulator and paste the link. Check the three postures (folded, half open, fully open) and that a key press reaches the Mac.

## Rules

- The phone sends key ids only. Never put shortcuts, bundle ids, URLs or scripts into anything sent to the phone.
- The Mac companion is not sandboxed on purpose (it posts keystrokes). Do not enable the App Sandbox.
- User-facing strings are English (global launch). No Korean in the apps.
- Deployment targets stay at iOS 18 and macOS 15. Guard newer APIs with `#available`.

## Launch prep (branch `feature/launch-prep`)

Adds things that could not be compiled or run where they were written. Verify each on the Mac:

- `Packages/DuoPadKit/Sources/DuoPadKit/Transport.swift`: WebSocket over TLS 1.2 with a pre-shared key derived from the pairing secret. Both apps now use it. Confirm a phone and Mac actually connect. If the TLS-PSK handshake fails, fix it here rather than falling back to plain TCP.
- `Apps/iOS/Sources/ProStore.swift`: StoreKit 2 non-consumable `app.duopad.ios.pro`. Add a StoreKit configuration file with that product to the scheme for local testing. Free users get the cover layout with six keys; demo mode shows everything.
- `Assets.xcassets` app icons for both apps.
- `docs/`: store listing, privacy policy, submission checklist.

## Retro Console screens (VU:DECK look)

- The pad screens are the design render itself, not drawn shapes. `Apps/iOS/Resources/Retro` holds one clean plate per screen (pocket, desk, full), keycap, chip, fader and lamp sprites, and `retro_layout.json` with every rect as a fraction of the image.
- `tools/retro/build_assets.py <design-dir> Apps/iOS/Resources/Retro` regenerates all of it from the 4K render and its manifest (Python with OpenCV, NumPy and Pillow). Do not hand-edit the PNGs.
- `RetroDeckView.swift` lays the live parts over the plate: keycaps with the key's own symbol and name, LCD text (bundled VT323), dial pointer, fader fill and knob, meter needle, link lamp, page chips. `PadView.swift` picks the screen: cover on its side is pocket, tabletop is desk, open landscape is full, and any upright screen (cover or open) is desk.
- The meter needle and LCD bars show the Mac's real audio output. The Mac companion measures it (`SpectrumAnalyzer` in DuoPadKit) and sends `levels` messages about 20 times a second while a phone is connected. Demo mode uses made-up movement and says DEMO. The BRT fader changes this phone's own brightness only.
- The wordmark is the way into settings.

## Keys, dial, faders, sound and haptics (interaction engine)

- The rules live in `Packages/DuoPadKit` and are tested there: `Interaction.swift` (`KeyTouchMachine`, `DialTracker`, `SliderTracker`, `KeyFunctionState`, `InteractionTiming`), `ClickSynth.swift` and `InteractionProfile.swift`.
- A key's physical press and its function state are separate. `KeycapButton` (`Apps/iOS/Sources/Interaction`) owns the press: the cap goes down with the finger, the command runs on release while the finger is still on the key, sliding off cancels, a hold calls `onLongPress` once. `AppModel.keyState(for:)` gives the function state (Active from the desktop's state; Pending, Success and Error from `noteKeyResult`).
- A press is never a scale. `KeycapSprite` slides the cap's top face down over its own front side, so the side gets shorter and the housing shades the face. No theme adds light on a press.
- Click sounds are synthesized from each theme's `InteractionProfile` (found by the theme's sound pack name), so there are no audio files. `FeedbackEngine` plays them (ambient audio session) with Core Haptics. Route new feedback through `FeedbackEngine.shared.play(_:)` rather than a UIKit feedback generator.
- Only the dial's pointer turns. The knob and its lighting are part of the plate.
- None of the iOS side has been compiled yet. On the phone, check: tap, slide off and back, hold, two keys at once, the dial at both ends, both faders, sound with the silent switch on and off.
