# Leonida 100%

A free, unofficial companion app for GTA 6 on the iPhone. It answers one question at a glance: **what do I do next, and what do I lose if I start it now?** It covers all 35 lines of the 100% checklist, the 91 story missions and the 55 trophies.

Native SwiftUI, iOS 17 or later. No accounts, no ads, no tracking: see [PRIVACY.md](PRIVACY.md).

## What it does

| Tab | What you find there |
|---|---|
| Now | Your next mission and how to start it, what to finish before the next point of no return, side quests that are open now |
| Map | The whole map with about 19,000 markers in layers, photos, door codes, animal spawn areas, day and night. Tick what you found |
| Progress | Your overall percentage, every checklist line with what is still missing and the nearest open collectible, all trophies |
| Story | All missions by chapter, choices and what they lead to, flowcharts, endings (hidden until you ask for them) |
| Search | Missions, collectibles, animals, vehicles, trophies and places in one search |

- What can be missed is open, done or missed. Once missed, it leaves your plan but stays on record.
- Every tick can be undone, and several playthroughs live side by side.
- Progress is saved on the device. The app makes a backup before anything drastic, and you can export and import your own.
- The bundled game data works offline. Map areas and photos work offline once you have opened them.
- **Ask** answers questions about your own progress on iPhones with Apple Intelligence and iOS 26. It runs on the device.

## Install

The app is not in the App Store. Every build is an unsigned IPA:

1. On the iPhone, download [Leonida100.ipa](https://github.com/LopeKinz/leonida100/releases/download/latest/Leonida100.ipa) from the [latest release](https://github.com/LopeKinz/leonida100/releases/tag/latest).
2. Open it in FlekDeck or LiveContainer and install it there. Any other tool that signs IPA files works too.
3. To update, install the new IPA over the old one. Export a backup in the app first, to be safe.

## How the data gets updated

All game content lives in the public repository [leonida100-data](https://github.com/LopeKinz/leonida100-data) as plain JSON.

- Each build includes a copy of it.
- The app looks for a newer version when it starts, at most every six hours, and downloads it only if something changed. **Check now** in the settings does the same at once.
- A download is used only if every file can be read. Otherwise the app keeps the data it has.
- Map markers come from GTAVIMap and Open GTA 6 Map and are synced daily in the data repository.

Found a mistake? Use **Report a mistake** on the page it is on, or open an issue in the [data repository](https://github.com/LopeKinz/leonida100-data/issues/new/choose). App bugs and ideas belong [here](https://github.com/LopeKinz/leonida100/issues/new/choose).

## Build

You do not need a Mac. A push to `main` runs [`build-ipa.yml`](.github/workflows/build-ipa.yml): it fetches the data, generates the Xcode project from [`project.yml`](project.yml) with XcodeGen, builds with the newest Xcode and publishes the IPA as the `latest` release.

Checks that need no release:

- `tools/logic/run.sh <data folder>` compiles the app's rules (missions, deadlines, trophies, percentages, saving) and runs them against the real data, on any computer with Swift.
- [`preview.yml`](.github/workflows/preview.yml) walks through the app in the simulator and keeps pictures of every screen plus an accessibility report. Start it by hand or push to the branch `preview`.

On a Mac:

```
git clone https://github.com/LopeKinz/leonida100-data data-repo && mv data-repo/data data
brew install xcodegen && xcodegen generate
open Leonida100.xcodeproj
```

## Credits

- Map tiles, markers, symbols and photos: [GTAVIMap](https://jeanropke.github.io/GTAVIMap/) by Jean Ropke. Its terms allow reuse of the collected data, subject to the rights of the game's owners.
- More markers and names: [Open GTA 6 Map](https://github.com/fbritoferreira/gta6) by fbritoferreira, data licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), changed for this app.
- Every entry lists the guides it was checked against under Sources.

## Disclaimer

This is an unofficial fan project. It is not affiliated with, endorsed by or sponsored by Rockstar Games or Take-Two Interactive. Grand Theft Auto and all related names, images and trademarks belong to their owners.
