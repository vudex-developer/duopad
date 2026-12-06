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
- Key pictures: for keys the user sets to open an app or a website, the Mac sends the installed app's icon or the site's own icon (fetched from that site only, `KeyIcons.swift`) as PNG in an `icons` message, named by a content hash in `PadKey.image`. No third-party logo is bundled in either app, and store screenshots use the default deck without third-party icons.
- The Mac companion is not sandboxed on purpose (it posts keystrokes). Do not enable the App Sandbox.
- VU:DECK 1.0 is English only (Global Release Plan v1.0). Source strings in code are English; the String Catalog keeps the structure for later languages (see "Prices, launch period and localization").
- Deployment targets stay at iOS 18 and macOS 15. Guard newer APIs with `#available`.

## Launch prep (branch `feature/launch-prep`)

Adds things that could not be compiled or run where they were written. Verify each on the Mac:

- `Packages/DuoPadKit/Sources/DuoPadKit/Transport.swift`: WebSocket over TLS 1.2 with a pre-shared key derived from the pairing secret. Both apps now use it. Confirm a phone and Mac actually connect. If the TLS-PSK handshake fails, fix it here rather than falling back to plain TCP.
- `Apps/iOS/Sources/ProStore.swift`: StoreKit 2 non-consumable `app.duopad.ios.pro`. Add a StoreKit configuration file with that product to the scheme for local testing. See the entitlements section below for what is free.
- `Assets.xcassets` app icons for both apps.
- `docs/`: store listing, privacy policy, submission checklist.

## Themes and screens (VU:DECK look, plan v0.4)

- The pad screens are the design renders themselves, not drawn shapes. Each theme is one folder, `Apps/iOS/Resources/Themes/<themeId>/` (a folder reference in the app, so themes share file names): `theme.json` (the `ThemeManifest` in DuoPadKit), `layout.json` (every rect as a fraction of that screen's image), one clean plate per screen (`pocket`, `desk`, `full`), and keycap, chip, fader and lamp sprites named `<mode>_<part>.png`. Adding a theme is adding a folder.
- Theme ids: `retro-original`, `minimal`, `dark-soft-touch`, `color-pop-pearl-pink`. `ThemeStore.shared` (iOS) loads and draws them. The user's choice is stored in `model.entitlements.selection`; change it with `model.entitlements.apply(item)`, which checks ownership. AppModel forwards `entitlements.activeThemeID` to `ThemeStore.shared.select(_:)`.
- `enum Retro` in `RetroTheme.swift` is a facade over the active theme (the name is historical). Use `Retro.ink`, `Retro.legend`, `Retro.image("desk_plate")`, `Retro.capArt(...)` instead of hardcoded colours or file names.
- Keycap colour: a theme without `capTones` colours a key by its `emphasis` (plain, accent, go). A theme with `capTones` (Color Pop) colours by position, from the `tone` each key position has in `layout.json`.
- Color Pop adds no light: every glow flag in its `lightingPolicy` is false. Never add glow, bloom or press light unless the active theme's flag is true.
- `tools/retro/build_assets.py <design-dir> Apps/iOS/Resources/Themes/retro-original` regenerates the Retro set from the 4K render and its manifest (Python with OpenCV, NumPy and Pillow). The other three come from the design thread's generator; sources are in the project files under `duopad/design/themes/`. Do not hand-edit the PNGs. After a new cut, run the fix-up scripts in `tools/themes/` in this order: `rebuild_lcds.py` (LCD windows from the render), `clean_chips.py` (page chips), `trim_cap_tops.py` (measures the strip above each cap sprite into `cap_tops.json`; the app hides it while a key is up), `make_meter_face.py`, `make_desk_spacer.py`, `find_cap_faces.py` (where each cap's top face is, for centring the legends).
- `RetroDeckView.swift` lays the live parts over the plate: keycaps with the key's own symbol and name, LCD text (bundled VT323), dial pointer, fader fill and knob, meter needle, link lamp, page chips. `PadView.swift` picks the screen: cover on its side is pocket, tabletop is desk, open landscape is full, and any upright screen (cover or open) is desk.
- The meter needle and LCD bars show the Mac's real audio output. The Mac companion measures it (`SpectrumAnalyzer` in DuoPadKit) and sends `levels` messages about 20 times a second while a phone is connected. Demo mode uses made-up movement and says DEMO. The BRT fader changes this phone's own brightness only.
- The wordmark is the way into settings.
- App Store screenshots: a DEBUG build launched with `-StoreScreenshots` runs demo mode without DEMO labels or the setup tip and with a neutral track name (`AppModel.storeScreenshots`). Use the default deck; the demo front app is the made-up "Editor". The camera ring is drawn only on the iPhone Duo cover held upright.

## State, settings and actions

- `AppModel` is the global state. `model.state` gives a `ControllerState` snapshot (DuoPadKit) that every theme and mode draws from; fields the Mac does not report are nil, meaning unknown, and must not be drawn as "off".
- `model.prefs` (`Preferences`, UserDefaults `preferences.v1`) holds user settings. Add fields there, with a default in `init(from:)`, instead of new UserDefaults keys.
- Action ids (`ActionID`, `ActionRegistry.standard`) name what a key does ("media.playPause"). `PadDeck.actionIDs` maps key id to action id and is the only action information the phone receives.
- After handling a key press the Mac answers with `keyResult {keyID, ok}`.

## Keys, dial, faders, sound and haptics (interaction engine)

- The rules live in `Packages/DuoPadKit` and are tested there: `Interaction.swift` (`KeyTouchMachine`, `DialTracker`, `SliderTracker`, `KeyFunctionState`, `InteractionTiming`), `ClickSynth.swift` and `InteractionProfile.swift`.
- A key's physical press and its function state are separate. `KeycapButton` (`Apps/iOS/Sources/Interaction`) owns the press: the cap goes down with the finger, the command runs on release while the finger is still on the key, sliding off cancels, a hold calls `onLongPress` once. `AppModel.keyState(for:)` gives the function state (Active from the desktop's state; Pending, Success and Error from `noteKeyResult`).
- A press is never a scale. `KeycapSprite` slides the cap's top face down over its own front side, so the side gets shorter and the housing shades the face. No theme adds light on a press.
- Click sounds are synthesized from each theme's `InteractionProfile` (found by the theme's sound pack name), so there are no audio files. `FeedbackEngine` plays them (ambient audio session) with Core Haptics. Route new feedback through `FeedbackEngine.shared.play(_:)` rather than a UIKit feedback generator.
- Only the dial's pointer turns. The knob and its lighting are part of the plate.
- Dark Soft Touch has no dial on Desk and Full Deck: an upright volume fader (`vfader` in its layout.json, `RetroVerticalFaderLayer`) on the same volume binding. The plate holds the panel and the empty groove; the app draws the 0 to 100 scale, the cyan level and the handle. `tools/themes/make_vertical_fader.py` builds those plates, the handle sprite and the layout entries from the final 4K render (project files `duopad/design/vudeck-dark-soft-touch-4k/`). Pocket and the other themes keep their dial.
- None of the iOS side has been compiled yet. On the phone, check: tap, slide off and back, hold, two keys at once, the dial at both ends, both faders, sound with the silent switch on and off.

## Entitlements, Pro and the Design Store

- Rules (Master Plan v0.4): all three screens and every built-in key are free. Free limits user-defined keys to six (`FreeLimits`, `CustomKeys` in `Plan.swift`). Pro adds widgets, profiles, pages, macros and automatic switching. In 1.0 (Global Release Plan v1.0) the Pro sheet and store copy list only premium themes, LCD widgets and unlimited keys; the Design Store is DEBUG only (`EntitlementManager.designStoreAvailable`) until 1.2. Design packs are owned separately from Pro: Pro does not include packs, and a pack unlocks no Pro feature.
- `DuoPadKit/Entitlements.swift` is the model: `EntitlementSet`, `Requirement` (in manifests the string `"free"`, `"pro"`, `"pack:<item id>"` or `"pro|pack:<item id>"`), `ProFeature`, `UpgradeTrigger`, and the protocol `EntitlementChecking`.
- `DuoPadKit/StoreCatalog.swift` is the shelf. Which launch theme is free, with Pro, or sold alone is the table `StoreCatalog.themeAvailability`. Decided: Retro free, the other three with Pro. Pack prices are in US cents in `packPriceUSDCents` (theme 4.99, display and keycap 2.99, dial, sound and preset 1.99).
- On the phone ask `model.entitlements` (`EntitlementManager`): `allows(_:)`, `access(_:)`, `gate(_:trigger:)`, `requestUpgrade(_:intent:)`, `activeThemeID`, `apply(_:)`. Do not read `ProStore.isPro` or keep a purchase flag of your own.
- The Pro offer opens only from an `UpgradeTrigger`. Anything that fires during ordinary key use must pass `intent: .passive` (shown once per launch). No Pro badges or offers on the main controller.
- Test purchases (`SimulatedLedger`), the plan preview and design review exist in DEBUG builds only and every control says it is a simulation. A release build trusts StoreKit alone. Do not weaken that.
- The Mac applies the key limit. The phone reports its plan with the `plan` message; keys past the limit go out with `locked: true` and the Mac does not run them.

## LCD widget engine

- Rules and data are in `Packages/DuoPadKit/Sources/DuoPadKit/Widgets` and are tested: `WidgetRegistry` (every widget, the displays and modes it supports, its entitlement, provider and renderer), `WidgetData` and `WidgetDataStatus` (the contract between providers and renderers), `WidgetProviders` (pure functions of a `WidgetContext`), `FocusTimer`, `WorldClock`, `LCDStyles` (D01 to D08, separate from data) and `WidgetSettings` (what the user chose, stored as JSON under `widgetSettings.v1`).
- On the phone: `WidgetEngine.swift` (state, preview for free users, storage), `LCDWidgetViews.swift` (`LCDLayer` for the LCDs of each screen, `GaugeLayer` for the meter), `WidgetSettingsView.swift` (opened by touching and holding an LCD). Swiping an LCD steps through its widgets.
- Desk has three displays: main LCD, gauge, sub LCD. Pocket and Full have one LCD that shows the clock and the sub widget's key figure.
- Release builds offer only widgets with real data: `WidgetRegistry.all` leaves out every `isSampleOnly` widget unless `DEBUG` is set (`WidgetRegistry.library` has them all). In 1.0 that is Clock, Daily Status, Focus Timer, World Clock and the VU, Volume and Phone Battery gauges. Test both with `swift test` and `swift test -c release -Xswiftc -enable-testing`.
- Widgets with `isSampleOnly` have no real source yet. Their provider returns status `.demo` and the LCD shows a DEMO tag. Never return `.connected` for made-up values. To connect a real source, replace the provider function and clear `isSampleOnly`.
- To add a widget: one line in `WidgetRegistry.all`, one provider case, and a block list in `SubFace.blocks` if the default layout does not suit it.
- Entitlements go through `WidgetEntitlementSource`. Today that is `PlanEntitlements(plan:)`.
- These files were syntax-checked on Linux only. The first Xcode build may show type errors.

## Prices, launch period and localization

- Pro: 29.99 USD regular, 19.99 USD launch price, bought once (non-consumable `app.duopad.ios.pro`), no subscription. Design packs are non-consumables named `app.duopad.ios.pack.<item id>` (`ProStore.packProductID`).
- No charged price is written in the app. Every price shown to a buyer is `Product.displayPrice` from StoreKit, in the storefront's currency. Until a product loads, no figure is shown. `StoreItem.priceUSDCents` is planning data, shown in DEBUG only and labelled as planned.
- The launch period and the prices, per storefront, live in `Apps/iOS/Resources/Store/pricing_policy.json` (`PricingPolicy` in DuoPadKit), not in code. `PricingPolicyStore.remoteURL` can point at a hosted copy with a higher `version`. The launch note is shown only where it can be checked: the storefront has both a `launchPrices` and a `regularPrices` entry in the buyer's currency and the App Store price equals the launch price. A US dollar figure is never used for another storefront; anything that cannot be checked shows the App Store price alone. The period ends at `launchEndsAt`, or `launchDays` (30) after `launchStartsAt`; with neither set, no date is shown and the note goes when the App Store price leaves the launch price. Both price tables must match App Store Connect.
- The launch note names the price that applies afterwards. Never show it as a struck-through or "was" price: it is a first release, so nobody has paid the regular price.
- Local StoreKit testing: `Apps/iOS/DuoPad.storekit` (Run scheme only) and the `DuoPadStoreTests` target (`Apps/iOS/Tests/StoreKitLocalTests.swift`, `SKTestSession`): buy, relaunch, restore, refund, Ask to Buy, failure, Pro and packs apart, launch note by storefront. Manual phone steps: `docs/storekit-local-testing.md`.
- Ownership comes only from verified `Transaction.currentEntitlements` (checked at launch, on every return to the foreground, and on transaction updates). Pro and each pack are owned independently.
- Source strings are English. 1.0 ships English only: `python3 tools/l10n/build_catalog.py Apps/iOS/Resources/Localizable.xcstrings` writes the catalog with keys and no translations. The Korean and Japanese rows stay in that script for a later release (`--with-translations`). Edit the table in that script, not the catalog. A `String` shown to the user must be made with `String(localized:)`.

## Names

- The product is VU:DECK; the Mac app is VU:DECK Companion. Everything a user reads says so. Internal names (targets, DuoPadKit, the `duopad://` link scheme, the `_duopad._tcp` Bonjour type, the Application Support folder) stay as they are until the bundle IDs are switched.

## Development-signed Mac companion (for testing keys)

- macOS ties the Accessibility permission to the app's signature. An unsigned build (`CODE_SIGNING_ALLOWED=NO`) loses it on every rebuild, and shortcut and media keys then answer `ok: false`.
- For key tests build with the existing Apple Development certificate, team ID on the command line only (never in a file): `xcodebuild -scheme DuoPadMac -configuration Debug -destination 'platform=macOS' DEVELOPMENT_TEAM=<team> CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates build`, then copy the app to a fixed place such as `~/Applications/DuoPad Dev/DuoPad.app` and run it from there.
- The owner adds that copy under System Settings > Privacy & Security > Accessibility. An entry left from an earlier unsigned build does not count: delete it and add the signed copy. Agents do not change permissions themselves.
- Shortcut keys go to whichever app is in front. Do not run key tests while someone is using the Mac.
- This is development signing only. No Developer ID, no notarization, no distribution certificate.
