# VU:DECK 1.0: App Store submission materials

English (US) only for 1.0. Everything here describes what the 1.0 Release build actually does. If a feature is not in the Release build, it is not in this listing.

Items marked **[pending]** are waiting on a decision or an account step. Do not submit while any of them is still a placeholder.

## App information

| Field | Value |
| --- | --- |
| Name (30 characters max) | VU:DECK – Desktop Controller |
| Subtitle (30 characters max) | Realistic control deck for Mac |
| Seller / company | VUDEX Co., Ltd. (the account's conversion from individual to organization was requested on 2026-12-05 and is waiting for Apple; create the app record only after it is approved so the seller name is the company's) |
| Primary language | English (U.S.) |
| Primary category | Utilities |
| Secondary category | Productivity |
| Version | 1.0.0 |
| iOS bundle ID | `com.vudex.vudeck` **[pending: proposed; the code still uses `app.duopad.ios` until the ID is registered]** |
| SKU | `VUDECK-IOS-001` |
| Devices | iPhone only (iOS 18 or later) **[pending: the project still targets iPhone and iPad; switch to iPhone only before archiving, or add iPad 13-inch screenshots]** |
| Price | Free, with one in-app purchase |
| Age rating | 4+ expected (answer the questionnaire: no objectionable content, no web access, no user content) |
| Copyright | 2026 VUDEX Co., Ltd. |
| Privacy Policy URL | **[pending: VUDEX website]** |
| Support URL | **[pending: VUDEX website]** |
| Marketing URL (optional) | **[pending: VU:DECK product page]** |

Names, subtitle and screenshots must not mention prices (App Review Guideline 2.3.7). "iPhone Duo" is Apple's product name: use it only to say which devices the layouts are made for, never as part of the app name.

### Third-party app names (app presets)

VU:DECK 1.0 offers ready-made keys for popular apps (Mac key editor > Popular apps on this Mac, listing only apps installed on that Mac). A key that opens an app shows that app's icon as installed on the user's Mac; a key that opens a website shows the icon VU:DECK Companion fetches from that website. VU:DECK bundles no third-party icons or logos. In store material:

- **Name, subtitle, keywords, promotional text, screenshots and app preview:** no third-party app or company names and no third-party logos (Guidelines 2.3.7, 4.1(c), 5.2.1). Screenshots use the built-in deck or keys with generic names and symbols: no app or website keys showing another company's icon.
- **Never write "GPT"** in any form, or "official", "integration", "partner" or "works with" next to another company's product.
- **Description:** describe the presets generically (see below). If a list of names is wanted later, keep it to one sentence and add: "App names are trademarks of their owners. VU:DECK is not affiliated with or endorsed by them."

## In-app purchase

| Field | Value |
| --- | --- |
| Type | Non-Consumable |
| Reference name | VU:DECK Pro Lifetime |
| Product ID | `com.vudex.vudeck.pro.lifetime` **[pending: proposed; the code still uses `app.duopad.ios.pro`]** |
| Display name | VU:DECK Pro |
| Description (55 characters max) | Premium themes, LCD widgets and unlimited custom keys |
| Price | Base country United States. Launch price USD 19.99, then USD 29.99. Other countries use App Store equivalents in local currency |
| Price schedule | USD 19.99 from launch; scheduled change to USD 29.99 at the end of the launch period (default 30 days after release) **[pending: end date]** |
| Family Sharing | **[pending: decide]** |
| Review screenshot | The Pro sheet (Settings > See What Pro Adds) on a device signed in to a Sandbox account |
| Review notes | See "Notes for App Review" below |

The first in-app purchase has to be submitted together with the app version. Attach it to version 1.0.0 before submitting.

After the price schedule is saved, copy the launch price and the scheduled regular price for each storefront, and the launch start or end date, into `Apps/iOS/Resources/Store/pricing_policy.json` (`launchPrices`, `regularPrices`, `launchStartsAt` / `launchEndsAt`). A storefront without both prices in its own currency shows only the current App Store price and no launch-price line.

## Promotional text (170 characters max)

A realistic desk controller for your Mac. Press real-looking keycaps, turn the dial, watch the LCD and VU meter move with your Mac. One purchase, no subscription.

## Description

VU:DECK turns your iPhone into a physical-feeling control deck for your Mac.

Every control is drawn from studio renders of real hardware: keycaps that sink and spring back when you press them, a rotary dial, faders, a backlit LCD and an analog VU meter. Each press has its own click and haptic tap.

THREE LAYOUTS
• Pocket: the essential keys, large and easy to hit.
• Desk: a status LCD, gauges and keys, made to stand on your desk.
• Full Deck: a full keyboard of controls with a jog dial and faders.
On iPhone Duo the layout follows the fold: folded, standing half open, or fully open. On other iPhones, pick the layout in Settings.

CONTROL YOUR MAC
• Send keyboard shortcuts to any app
• Open apps, with ready-made keys for popular music, chat, design, coding and AI apps
• Play, pause, skip and mute
• Set your Mac's volume with the dial, or the upright fader on Dark Soft Touch
• Set up keys on your Mac in VU:DECK Companion: pick an app, a website or a shortcut, with a live preview of your pad
• Keys that open an app or a website show its icon

LIVE ON THE LCD
• Desk clock and the app in front on your Mac
• VU meter that moves with your Mac's sound
• Focus timer, world clock, Mac volume and phone battery gauges (Pro)

DESIGNS
Retro Original is included. Minimal, Dark Soft Touch and Color Pop Pearl Pink come with Pro.

FREE AND PRO
All three layouts, the Retro Original design, the built-in keys and up to six keys of your own are free.
VU:DECK Pro is a one-time purchase, not a subscription. It adds the premium designs, the LCD widgets and their display styles, LCD widgets that switch with the app in front on your Mac, and unlimited keys of your own.

PRIVATE BY DESIGN
Your iPhone and your Mac talk directly over your own Wi-Fi, encrypted. No account, no VU:DECK servers, no tracking. The phone only sends which key you pressed; your shortcuts stay on your Mac.

REQUIREMENTS
VU:DECK Companion, free for Mac (macOS 15 or later), on the same Wi-Fi network: [pending: download URL]
You can try every layout without a Mac: tap "Try It Without a Mac" on the first screen.

## Keywords (100 characters max, comma separated, no spaces)

macro,keypad,shortcut,controller,deck,stream,mac,remote,launcher,dial,fader,productivity,foldable

No third-party app or company names in keywords.

## What's New (1.0)

First release.

## Notes for App Review

> VU:DECK is a remote control deck for a Mac. Key presses are carried out by our free companion app, VU:DECK Companion, which runs on a Mac on the same Wi-Fi network.
>
> **Without a Mac:** on the first screen tap "Try It Without a Mac". Demo mode shows all three layouts with the built-in keys, the dial, the faders, sounds and haptics. LCD values that would come from a Mac (front app, VU meter, volume) move with made-up values and the LCD says DEMO. Demo mode ends when the app is closed.
>
> **Settings:** tap the VU:DECK wordmark on the controller. Settings > Layout switches between Pocket, Desk and Full Deck on any iPhone. Settings > Theme lists the four designs; the three premium designs open the Pro sheet.
>
> **With a Mac:** download VU:DECK Companion from [pending: download URL] (signed with Developer ID and notarized). Open it, choose Pair… from its menu bar icon, then scan the QR code with VU:DECK on the iPhone. Allow Accessibility for VU:DECK Companion when asked so that shortcuts reach other apps. A video of the full setup and of keys controlling a Mac: [pending: video URL].
>
> **App and website keys:** the key editor on the Mac offers ready-made keys for apps already installed on that Mac. A key that opens an app shows that app's icon, taken from the copy installed on the user's Mac; a key that opens a website shows the icon VU:DECK Companion requests from that website. VU:DECK bundles no other companies' icons or logos and is not affiliated with those apps or websites.
>
> **Music keys:** Play, Prev and Next act on the app in front (Music or Spotify directly, YouTube in a browser with its own shortcuts), so the user picks the player by bringing it forward.
>
> **In-app purchase:** "VU:DECK Pro" (non-consumable) unlocks the premium designs, the LCD widgets and their display styles, switching LCD widgets with the app in front on the Mac, and removes the six-key limit on keys the user adds. Open it from Settings > See What Pro Adds, from a premium theme, or from a Pro widget. Restore Purchases is in Settings and on the Pro sheet.
>
> **Permissions on iPhone:** Local Network, to find and connect to the user's own Mac (Bonjour `_duopad._tcp`). Camera, only to scan the pairing QR code.
>
> **Permissions on Mac (companion, outside the App Store):** Accessibility, to send shortcuts. System Audio Recording, to measure the output level for the VU meter; audio is not recorded, stored or sent, only a level. Automation for Music and Spotify, to show the current song and to play, pause or skip. The companion connects to the internet only to fetch the icon of a website the user put on a key, from that website.
>
> The iPhone app has no account, collects no data and contacts no server of ours.

## Screenshots

Take them from the Release build on a device, in English. Real screens only: a caption line above the device frame is fine, invented UI is not.

| Size | Status |
| --- | --- |
| iPhone 6.9-inch or 6.3-inch (for example 1206 × 2622, 1179 × 2556) | Required |
| iPhone Duo outer display 1398 × 2034 / inner display 2007 × 2853 | Optional now, required from April 2027 for builds with the iOS 27.1 SDK. Recommended: the fold is the product |
| iPad 13-inch | Required only if the app still runs on iPad |

No third-party app names or logos may be visible in any screenshot, including on keycaps, the LCD (front app name) and the Mac key editor. Use the built-in deck with Apple or generic keys, and set the LCD to the clock or a VU:DECK screen.

Suggested set:

1. Desk layout on iPhone Duo, standing half open, Retro Original: "A real control deck for your Mac"
2. Pocket layout on the cover display: "Folded: the keys you use most"
3. Full Deck layout, fully open: "Open: the whole deck"
4. The four designs side by side (one screenshot each is also fine): "Four studio-grade designs"
5. LCD widgets: VU meter and focus timer: "An LCD that is alive"
6. VU:DECK Companion key editor on a Mac: "Your shortcuts, set up on your Mac"

## App Preview (optional)

Up to 30 seconds, captured from the app only. Show the fold switching layouts and key presses with sound. The Mac side belongs in the review video, not in the preview.

## App Privacy (App Store Connect questionnaire)

Data Not Collected. The app has no analytics, advertising, accounts or developer servers. See `docs/privacy.md`.

The label covers the iPhone app only. Key icons reach the iPhone as images from the user's own Mac over the local link and are not collected by VUDEX, so the answer stays the same. (VU:DECK Companion, distributed outside the App Store, fetches website icons directly from the websites the user adds; this is described in the privacy policy.)

## Export compliance

Uses only encryption provided by Apple's operating system (TLS through Network.framework). `ITSAppUsesNonExemptEncryption` is `false` in Info.plist.
