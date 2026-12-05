# DuoPad: notes for coding agents

Read `README.md` first for what the product is and how the pieces fit.

## State

- `Packages/DuoPadKit` is tested (24 tests, `swift test`). Treat its wire protocol as stable: `Apps/Mac` and `Apps/iOS` must keep speaking the same messages.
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
- User-facing strings are Korean for now.
- Deployment targets stay at iOS 18 and macOS 15. Guard newer APIs with `#available`.

## Launch prep (branch `feature/launch-prep`)

Adds things that could not be compiled or run where they were written. Verify each on the Mac:

- `Packages/DuoPadKit/Sources/DuoPadKit/Transport.swift`: WebSocket over TLS 1.2 with a pre-shared key derived from the pairing secret. Both apps now use it. Confirm a phone and Mac actually connect. If the TLS-PSK handshake fails, fix it here rather than falling back to plain TCP.
- `Apps/iOS/Sources/ProStore.swift`: StoreKit 2 non-consumable `app.duopad.ios.pro`. Add a StoreKit configuration file with that product to the scheme for local testing. Free users get the cover layout with six keys; demo mode shows everything.
- `Assets.xcassets` app icons for both apps.
- `docs/`: store listing, privacy policy, submission checklist.
