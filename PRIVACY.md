# Privacy policy: Leonida 100%

_Last updated 2 January 2027_

Leonida 100% is a free, unofficial companion app for Grand Theft Auto VI, made by a fan. It is not affiliated with Rockstar Games or Take-Two Interactive.

## What the app collects

Nothing. There are no accounts, no analytics, no advertising, no tracking and no third-party code. The developer never receives any data from the app.

## What stays on your device

- **Your progress** is saved in the app's Documents folder as `progress.json`. Each playthrough includes its name, chapter, checked and missed items, counters, active guide, play goal, postponed suggestions, saved places, personal safe codes, ordered trip stops, activities at those stops and any destination mission.
- **Your last find** is the identifier of an in-game map marker you checked off. Leonida can use it to suggest nearby tasks or a trip starting point. The app does not access your phone's location or read your console. Changing chapters clears the last find, postponed suggestions and trip from the active playthrough.
- **Backups** in `Documents/Backups` contain the same playthrough data. Leonida saves a copy before a reset, an import, deleting a playthrough, a jump ahead in the story or completing a mission that can close an opportunity. It also backs up before converting older progress. It keeps the newest eight copies including manual checkpoints, so older copies may still contain items you cleared.
- **Reviewing a backup** runs locally. The preview gives counts of personal codes that would be replaced or removed without displaying their values. The saved files and exported JSON contain those codes in plain text. Only enter combinations from the game and share backups with care.
- **Settings**, such as map layers, the last open page and up to six recent searches (queries containing a sequence of four or more digits are excluded), are saved in the app's own preferences.
- **Downloaded game data, map areas and pictures** are saved so that they work offline.

You can see the Documents folder in the Files app. If you back up your iPhone, for example to iCloud, that backup can include this folder and the settings. A backup file leaves the app only when you export and share it yourself. Deleting the app deletes everything listed here. If you run it inside another app such as LiveContainer or FlekDeck, all of this is kept there, so delete it there.

## What the app downloads

The app contacts these three hosts by itself, over HTTPS:

| Host | For |
|---|---|
| `raw.githubusercontent.com` | Updates of the game data |
| `jeanropke.github.io` | Map symbols from GTAVIMap |
| `map-tiles.b-cdn.net` | Map areas and in-game photos from GTAVIMap |

Like every web server, they see your IP address and which file was requested, and handle that under their own privacy policies. The app uses no cookies and sends no identifier, no progress and nothing you typed.

Source links, video searches and feedback forms open outside the app, and only when you tap them. The form for a mistake opens with the name of the entry filled in. What you post on GitHub is public.

## Ask

Ask looks up answers in the game data and the active playthrough on your device. It can show a personal code you saved for a safe. Ask does not save questions or answers to disk. On compatible iPhones with iOS 26 or later, you can request a summary from Apple’s on-device model for eligible answers. Leonida excludes personal safe codes from the model’s supporting facts and shows code answers directly.

## Children

The app is a guide to a game rated for adults and is not aimed at children. It collects no data from anyone.

## Changes and contact

Changes to this policy are published in this repository. Questions: [open an issue](https://github.com/LopeKinz/leonida100/issues/new/choose).
