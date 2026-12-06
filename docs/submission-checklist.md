# VU:DECK 1.0 submission checklist

Status labels follow the Global Release Plan v1.0: Completed, Reusable from VHAS, Development Required, Device Test Required, Account Holder Action Required, Apple Approval Required, Post-launch Update. Nothing is Completed until it has been seen working in a build or on a device. The live status report is the readiness review document; this file is the working list for the submission itself.

## Account holder (VUDEX representative)

Only the Apple Developer account holder can do these.

- [x] Request the conversion of the Apple Developer account from individual to organization: VUDEX Co., Ltd., D-U-N-S 963275753 (requested 2026-12-05). Membership and developer agreement are active.
- [ ] Conversion approved by Apple (Apple Approval Required). The team ID stays the same. Every item below that creates something on the account waits for this, so it is created under VUDEX Co., Ltd.
- [ ] Keep every VHAS certificate, profile and app record as it is. Nothing for VU:DECK is done by revoking or replacing them.
- [ ] After approval: Paid Apps Agreement active, with banking and tax forms complete. In-app purchases cannot be sold or fully tested until it is. (Apple Approval Required: processing can take time.)
- [ ] EU Digital Services Act trader status confirmed. A trader's address, phone and email are shown on the EU product page. (Apple Approval Required: verification.)
- [ ] Register the App IDs: iOS `com.vudex.vudeck` with In-App Purchase, Mac `com.vudex.vudeck.companion`. Bundle IDs cannot be changed after the first upload.
- [ ] Create the app record: name "VU:DECK – Desktop Controller", SKU `VUDECK-IOS-001`, primary language English (U.S.). App Store Connect confirms here whether the name is free.
- [ ] Create the non-consumable `com.vudex.vudeck.pro.lifetime` at USD 19.99 and schedule the change to USD 29.99 at the end of the launch period (default 30 days after release).
- [ ] Create Sandbox testers (at least United States, plus one non-USD storefront such as Korea or Japan).
- [ ] Certificates: Apple Distribution (App Store, TestFlight) and Developer ID Application (Mac Companion outside the App Store). Developer ID Application can only be created by the account holder. See `docs/mac-distribution.md`.
- [ ] Notarization credential: an app-specific password or an App Store Connect API key for `notarytool`.
- [ ] Domain and hosting on the VUDEX website for the product page, privacy policy, support page and the Mac Companion download; a support email address.
- [ ] Age rating questionnaire, App Privacy ("Data Not Collected"), Family Sharing choice for Pro.
- [ ] Final review on a real iPhone Duo of all four designs, key feel, sound and haptics.
- [ ] Choose the release date and release manually after approval.

## Development team

- [ ] Switch bundle IDs, product ID and pack product IDs in `project.yml`, `ProStore.swift` and the StoreKit configuration file to the confirmed IDs.
- [ ] Decide iPhone only for 1.0 (`TARGETED_DEVICE_FAMILY: "1"`), or prepare iPad 13-inch screenshots and test on iPad.
- [ ] Add `PrivacyInfo.xcprivacy` to both apps (UserDefaults, reason CA92.1).
- [ ] VU:DECK app icon for iOS (1024 px) and Mac.
- [ ] Fill `pricing_policy.json` with each storefront's launch and regular price and the launch dates once the price schedule exists.
- [ ] Mac Companion: first-run permission guide, launch at login, "please update VU:DECK Companion" message when the protocol versions differ.
- [ ] Mac Companion release: Developer ID signing, hardened runtime (already on), notarization, stapling, DMG, Gatekeeper check on a second Mac.
- [ ] Website pages in English: product, download, installation guide, privacy policy (`docs/privacy.md`), support, FAQ.
- [ ] Store listing, review notes and in-app purchase text from `docs/appstore.md`; replace every [pending] item.
- [ ] Screenshots from the Release build on a device; review video of pairing and keys controlling a Mac.
- [ ] Archive a Release build, upload, internal TestFlight.

## Device tests (Release build, through TestFlight)

- [ ] iPhone Duo: Pocket, Desk and Full Deck follow the fold; Desk split direction; rotation.
- [ ] A regular iPhone: layout picker, memory with 4K plates.
- [ ] All four designs: keycap press and return, dial (upright volume fader on Dark Soft Touch Desk and Full Deck), faders, sound with the silent switch on and off, haptics.
- [ ] Mac: pairing by QR, reconnect after sleep and Wi-Fi change, shortcuts, opening apps and websites, app and website icons on keys (and offline: key keeps its symbol), Play/Next/Prev with Music, Spotify and YouTube in front, key editor (presets list only installed apps, six-key limit), volume dial, LCD data, unpair and re-pair, quick repeated presses (no double actions). macOS 15 and macOS 26.
- [ ] LCD widgets with real data: Clock, Daily Status, VU Meter, Focus Timer, World Clock, Volume, Phone Battery. No sample widget appears.
- [ ] Purchase: price in local currency, launch-price line only where the policy matches, Sandbox purchase, Restore Purchases after delete and reinstall, refund turns Pro off, free plan locks keys past six.
- [ ] Demo mode ("Try It Without a Mac") in the Release build.
- [ ] Two hours of continuous use: battery, heat, connection.

## Submission

- [ ] Attach the in-app purchase to version 1.0.0.
- [ ] Enter the listing, screenshots, review notes and URLs.
- [ ] Submit the app and the in-app purchase for review (Apple Approval Required).
- [ ] After approval: release in all storefronts, confirm the scheduled price change, watch crash reports and support mail.

## Known risks to state in the review notes or plan for

- The app needs VU:DECK Companion to control a Mac (Guideline 4.2.3). Demo mode and the review video cover review without a Mac.
- Networks that block traffic between devices (offices, cafés, hotel Wi-Fi) prevent pairing. The support page should say so.
- Shortcuts use US keyboard key positions; on other layouts (AZERTY, QWERTZ, Dvorak) a shortcut can type a different letter.
- The hinge layouts have been checked on one iPhone Duo only.
