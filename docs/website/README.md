# VU:DECK pages for the VUDEX website

Copy for the VU:DECK section of the existing VUDEX website. Plain Markdown so it can be pasted into whatever the site is built with. English only (Global Release Plan v1.0).

| Page | File | Suggested path | Used by |
| --- | --- | --- | --- |
| Product landing page | `index.md` | `/vudeck` | App Store marketing URL |
| Mac Companion download | `download.md` | `/vudeck/download` | App Store description, review notes, in-app pairing screen |
| Installation guide | `install.md` | `/vudeck/install` | Download page, support |
| Support | `support.md` | `/vudeck/support` | App Store Support URL (required) |
| FAQ | `faq.md` | `/vudeck/faq` | Support page |
| Privacy policy | `../privacy.md` | `/vudeck/privacy` | App Store Privacy Policy URL (required) |
| Pricing policy file (optional) | `Apps/iOS/Resources/Store/pricing_policy.json` | `/vudeck/pricing_policy.json` | Only if the app's remote pricing URL is turned on; then update the privacy policy first |

Rules for every page:

- Describe only what the 1.0 Release build does. Planned features (macros, profiles, Design Store, OBS and other integrations, Windows) are not named as available. A short "coming later" line is fine where it helps, without dates.
- Prices: say "one-time purchase, no subscription". Do not print a struck-through or "was" price. If a page names the launch price, it must also say until when and what it will be after, and it must be updated the day the price changes.
- Say "VU:DECK" and "VU:DECK Companion". "iPhone Duo" only describes which devices the folding layouts are made for.
- App presets: name other apps only in body text, never in page titles, headings, image alt text or images; no third-party logos; never "GPT", "official", "integration" or "partner". Where apps are listed by name, add: "App names are trademarks of their owners. VU:DECK is not affiliated with or endorsed by them."
- Keep the support email and download link identical on every page and in App Store Connect.

Placeholders to fill: `[support email]`, `[App Store link]`, `[download link]`, `[version]`, `[file size]`, `[release date]`, `[launch end date]`.

Images: use real screenshots from the Release build (the same set as the App Store) and a photo or render of an iPhone Duo standing half open on a desk. The 4K theme renders in the design folder are concept art; show them only if they match what the app draws.
