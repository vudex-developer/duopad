# DuoPad: notes for coding agents

Read `README.md` first for what the product is and how the pieces fit.

## State

- `Packages/DuoPadKit` is tested (`swift test`). Treat its wire protocol as stable: `Apps/Mac` and `Apps/iOS` must keep speaking the same messages.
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

## Themes and screens (VU:DECK look, plan v0.4)

- The pad screens are the design renders themselves, not drawn shapes. Each theme is one folder, `Apps/iOS/Resources/Themes/<themeId>/` (a folder reference in the app, so themes share file names): `theme.json` (the `ThemeManifest` in DuoPadKit), `layout.json` (every rect as a fraction of that screen's image), one clean plate per screen (`pocket`, `desk`, `full`), and keycap, chip, fader and lamp sprites named `<mode>_<part>.png`. Adding a theme is adding a folder.
- Theme ids: `retro-original`, `minimal`, `dark-soft-touch`, `color-pop-pearl-pink`. `ThemeStore.shared` (iOS) loads them; `activeThemeID` is the one place to read the theme and `select(_:)` the one place to change it. It does not gate: check entitlement before calling `select`.
- `enum Retro` in `RetroTheme.swift` is a facade over the active theme (the name is historical). Use `Retro.ink`, `Retro.legend`, `Retro.image("desk_plate")`, `Retro.capArt(...)` instead of hardcoded colours or file names.
- Keycap colour: a theme without `capTones` colours a key by its `emphasis` (plain, accent, go). A theme with `capTones` (Color Pop) colours by position, from the `tone` each key position has in `layout.json`.
- Color Pop adds no light: every glow flag in its `lightingPolicy` is false. Never add glow, bloom or press light unless the active theme's flag is true.
- `tools/retro/build_assets.py <design-dir> Apps/iOS/Resources/Themes/retro-original` regenerates the Retro set from the 4K render and its manifest (Python with OpenCV, NumPy and Pillow). The other three come from the design thread's generator; sources are in the project files under `duopad/design/themes/`. Do not hand-edit the PNGs.
- `RetroDeckView.swift` lays the live parts over the plate: keycaps with the key's own symbol and name, LCD text (bundled VT323), dial pointer, fader fill and knob, meter needle, link lamp, page chips. `PadView.swift` picks the screen: cover on its side is pocket, tabletop is desk, open landscape is full, and any upright screen (cover or open) is desk.
- The meter needle and LCD bars show the Mac's real audio output. The Mac companion measures it (`SpectrumAnalyzer` in DuoPadKit) and sends `levels` messages about 20 times a second while a phone is connected. Demo mode uses made-up movement and says DEMO. The BRT fader changes this phone's own brightness only.
- The wordmark is the way into settings.

## LCD widget engine

- Rules and data are in `Packages/DuoPadKit/Sources/DuoPadKit/Widgets` and are tested: `WidgetRegistry` (every widget, the displays and modes it supports, its entitlement, provider and renderer), `WidgetData` and `WidgetDataStatus` (the contract between providers and renderers), `WidgetProviders` (pure functions of a `WidgetContext`), `FocusTimer`, `WorldClock`, `LCDStyles` (D01 to D08, separate from data) and `WidgetSettings` (what the user chose, stored as JSON under `widgetSettings.v1`).
- On the phone: `WidgetEngine.swift` (state, preview for free users, storage), `LCDWidgetViews.swift` (`LCDLayer` for the LCDs of each screen, `GaugeLayer` for the meter), `WidgetSettingsView.swift` (opened by touching and holding an LCD). Swiping an LCD steps through its widgets.
- Desk has three displays: main LCD, gauge, sub LCD. Pocket and Full have one LCD that shows the clock and the sub widget's key figure.
- Widgets with `isSampleOnly` have no real source yet. Their provider returns status `.demo` and the LCD shows a DEMO tag. Never return `.connected` for made-up values. To connect a real source, replace the provider function and clear `isSampleOnly`.
- To add a widget: one line in `WidgetRegistry.all`, one provider case, and a block list in `SubFace.blocks` if the default layout does not suit it.
- Entitlements go through `WidgetEntitlementSource`. Today that is `PlanEntitlements(plan:)`. The active theme id comes from `ThemeStore` through `WidgetTheme.activeID`.
- These files were syntax-checked on Linux only. The first Xcode build may show type errors.

## State, settings and actions

- `AppModel` is the global state. `model.state` gives a `ControllerState` snapshot (DuoPadKit) that every theme and mode draws from; fields the Mac does not report are nil, meaning unknown, and must not be drawn as "off".
- `model.prefs` (`Preferences`, UserDefaults `preferences.v1`) holds user settings. Add fields there, with a default in `init(from:)`, instead of new UserDefaults keys.
- Action ids (`ActionID`, `ActionRegistry.standard`) name what a key does ("media.playPause"). `PadDeck.actionIDs` maps key id to action id and is the only action information the phone receives.
- After handling a key press the Mac answers with `keyResult {keyID, ok}`.
