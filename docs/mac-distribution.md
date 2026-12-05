# VU:DECK Companion: Developer ID signing, notarization and distribution

VU:DECK Companion ships outside the Mac App Store, from the VUDEX website, because it posts keystrokes to other apps (not possible in the App Sandbox). macOS opens such an app without warnings only if it is signed with a **Developer ID Application** certificate, built with the **hardened runtime**, **notarized** by Apple, and has the notarization ticket **stapled**.

None of this has been done yet. This is the checklist and the commands.

## Timing: before and after the organization conversion

The Apple Developer account is converting from an individual to VUDEX Co., Ltd. (requested 2026-12-05, waiting for Apple). Apple Developer Support says the team ID stays the same through the conversion ([forum answer](https://developer.apple.com/forums/thread/853310)). What a certificate shows is a different matter: the name in a Developer ID certificate is fixed when it is created.

| Step | When | Why |
| --- | --- | --- |
| Code, scripts, website pages, local tests with the existing Apple Development certificate | Now | Nothing on the account changes |
| Keep the VHAS certificates, profiles and app records exactly as they are | Always | Never revoke or delete them for VU:DECK |
| Create the **Developer ID Application** certificate | After the conversion is approved | macOS shows "Developer ID Application: <name> (<team ID>)" to users. Created now, it would carry the individual's name for its five-year life |
| Create the **Apple Distribution** certificate for App Store and TestFlight builds | After approval | Same reason; the existing Apple Development certificate is enough until then |
| Register App IDs `com.vudex.vudeck` and `com.vudex.vudeck.companion` | After approval (low risk either way: the team ID stays) | Keeps every VU:DECK record created under the organization |
| Create the App Store Connect app record and the Pro in-app purchase | After approval and the Paid Apps agreement | The seller name on the App Store comes from the account; developers report the old personal name sticking to records made before a conversion ([forum report](https://developer.apple.com/forums/thread/813734)) |
| Notarization credential (app-specific password or App Store Connect API key) | After approval | Tied to the account holder or the organization's API keys |

## One-time setup (account holder, after approval)

1. In Xcode > Settings > Accounts, sign in with the account holder's Apple Account, select the VUDEX team, Manage Certificates > **+** > **Developer ID Application**. Only the account holder can create it. The team can have up to five.
2. Export the certificate with its private key (Keychain Access > My Certificates > Export, `.p12` with a strong password) and keep the file in the company's password manager. Without the private key, updates must be signed with a new certificate.
3. Create a notarization credential, either:
   - an app-specific password for the account holder's Apple Account (appleid.apple.com > Sign-In and Security), or
   - an App Store Connect API key (Users and Access > Integrations > App Store Connect API, role Developer). Keep the `.p8` file safe; it can be downloaded only once.
4. Store it in the Mac's keychain for `notarytool`:

   ```sh
   xcrun notarytool store-credentials vudeck-notary \
     --apple-id <account holder Apple Account> --team-id <TEAM ID> --password <app-specific password>
   # or with an API key:
   xcrun notarytool store-credentials vudeck-notary --key AuthKey_XXXX.p8 --key-id <KEY ID> --issuer <ISSUER ID>
   ```

## Project settings to confirm before the first signed build

> Shortcut: `TEAM_ID=<team id> tools/release/build_mac_release.sh` runs every step below in order (add `DRY_RUN=1` to print the commands only). The team ID stays on the command line and is never committed.


- [ ] `PRODUCT_BUNDLE_IDENTIFIER` for the Mac target: `com.vudex.vudeck.companion` (today `app.duopad.mac`).
- [ ] `DEVELOPMENT_TEAM` set for the Release configuration (not committed today; pass it on the command line or in a local xcconfig).
- [ ] `ENABLE_HARDENED_RUNTIME: YES` (already set) and `ENABLE_APP_SANDBOX: NO` (on purpose).
- [ ] Entitlements: `com.apple.security.automation.apple-events` (already set, for the Music app). Check on the first notarized build whether the System Audio Recording tap works under the hardened runtime as it does in the Debug build; if macOS refuses it, add the audio entitlement Apple's documentation names for that API rather than turning the hardened runtime off.
- [ ] `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` raised for every release.
- [ ] Architectures: build a universal app (`ARCHS = arm64 x86_64`) if Intel Macs are supported. Decide and state it on the download page.
- [ ] Info.plist usage texts present: Local Network, Apple Events, Audio Capture (already set).

## Release build, step by step

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen

# 1. Archive
xcodebuild -scheme DuoPadMac -configuration Release \
  -archivePath build/VUDECKCompanion.xcarchive \
  DEVELOPMENT_TEAM=<TEAM ID> archive

# 2. Export with Developer ID (ExportOptions.plist: method = developer-id, signingStyle = automatic, teamID = <TEAM ID>)
xcodebuild -exportArchive -archivePath build/VUDECKCompanion.xcarchive \
  -exportOptionsPlist tools/release/ExportOptions-DeveloperID.plist -exportPath build/export

# 3. Check the signature and the hardened runtime
codesign --verify --deep --strict --verbose=2 "build/export/VU:DECK Companion.app"
codesign -d --entitlements - --verbose=4 "build/export/VU:DECK Companion.app"   # look for flags=0x10000(runtime)

# 4. Make the DMG (drag-to-Applications layout), then sign it
hdiutil create -volname "VU:DECK Companion" -srcfolder build/export -ov -format UDZO build/VUDECK-Companion.dmg
codesign --sign "Developer ID Application: <name> (<TEAM ID>)" --timestamp build/VUDECK-Companion.dmg

# 5. Notarize and staple
xcrun notarytool submit build/VUDECK-Companion.dmg --keychain-profile vudeck-notary --wait
xcrun stapler staple build/VUDECK-Companion.dmg

# 6. Gatekeeper check
spctl --assess --type open --context context:primary-signature --verbose=2 build/VUDECK-Companion.dmg
spctl --assess --type execute --verbose=2 "build/export/VU:DECK Companion.app"
```

If notarization fails, `xcrun notarytool log <submission id> --keychain-profile vudeck-notary` lists the reasons (usually an unsigned nested binary, a missing timestamp or the hardened runtime off).

The product name of the Mac target is still `DuoPad`; the exported app name in these commands assumes it becomes "VU:DECK Companion". Adjust the paths to what the export actually produces.

## Gatekeeper and first-run test (on a second Mac, or a fresh user account)

- [ ] Download the DMG from the website link with Safari (so it gets the quarantine flag).
- [ ] Opens with the standard "downloaded from the Internet" prompt and no "unidentified developer" or "damaged" warning.
- [ ] Menu bar icon appears; Allow Shortcuts… opens the Accessibility pane; granting it makes shortcuts work without a restart.
- [ ] System Audio Recording prompt appears when the iPhone connects; the meter moves.
- [ ] Pairing from a phone with the App Store or TestFlight build of VU:DECK.
- [ ] Quit and reopen: pairing and keys kept.
- [ ] macOS 15 and the current macOS.

Accessibility and audio permissions are tied to the code signature. Testers who used a Debug build must allow them again for the Developer ID build; remove the old entry in System Settings first if the switch looks on but shortcuts fail.

## Publishing

- [ ] Upload the stapled DMG to the website; the link on the download page, in the App Store description and in the review notes must be the same.
- [ ] Publish the version, size, minimum macOS and release notes on the download page.
- [ ] Keep every released DMG; note its SHA-256 (`shasum -a 256`) in the release notes.
- [ ] The iOS app must be submitted only after this link works: App Review installs the Companion to test.

## Later

- Automatic updates (for example Sparkle, which needs its own signing key and an update feed on the website).
- Launch at login, a first-run permission guide and a "please update VU:DECK Companion" message are planned for 1.0 in the app code, not here.
