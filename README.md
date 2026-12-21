# Leonida 100%

Unofficial companion app for GTA VI: tracks the 35 requirements of the in-game
100% checklist ("A Long Road") plus all 55 trophies, and answers the question
**"I'm in chapter X — what can I do now, and what must I finish before moving on?"**

Native SwiftUI, iOS 17+ (Liquid Glass on iOS 26). Fan-made, not affiliated with Rockstar Games.

## Tabs

| Tab | Content |
|---|---|
| Dashboard | Overall %, the three checklist groups, remaining hours, trophies (55, with how-to, missable warnings, roadmap), quick tips, data version + update button |
| Now | Pick your chapter: points of no return, missables, unlocked-but-open categories, missions, choices, trophies, what unlocks later |
| Checklist | All 35 categories with counters; per category: unlock, trigger, how it works, tips, sources and a searchable list of every known location/entry |
| Map | Real game map (tiles and ~19,000 markers from [GTAVIMap](https://jeanropke.github.io/GTAVIMap/)): every collectible, activity, vehicle and animal spawn as toggleable layers, screenshots, door codes, tick markers as found |
| Story | 91 missions (how each one starts, what it unlocks), choices & consequences, per-chapter flowcharts, endings and the best-ending path |

Progress is stored on the device (UserDefaults) and keyed by stable ids from `data/`.

## Data

All content lives in the separate repository **leonida100-data** (`data/` folder, plain JSON).

- The IPA bundles a snapshot of it (checked out by the build workflow) for offline use.
- At launch the app checks `https://raw.githubusercontent.com/LopeKinz/leonida100-data/main/data/manifest.json`
  and downloads the content only when it changed. Change `DataStore.remoteBase` if the repository moves.
  **The data repository must be public.**
- A download is only used and cached if every file decodes, so a broken edit never breaks the app.
- Map tiles and screenshots are streamed from GTAVIMap's CDN and cached on the device.

## Build (no Mac needed)

Push to `main` (or run the workflow manually) → GitHub Actions (`.github/workflows/build-ipa.yml`)
generates the Xcode project with XcodeGen, builds an unsigned Release build and uploads
`Leonida100.ipa` as an artifact. Install it with LiveContainer/FlekDeck or sign it yourself.

