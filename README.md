<div align="center">

<picture><img src="docs/icon.png" width="96" alt="App icon: a road that winds across an island"></picture>

# Leonida 100%

**What do I do next,<br>and what do I lose if I start it now?**

A free, unofficial companion for GTA 6 on the iPhone, from the first mission to the last trophy.

<a href="https://github.com/LopeKinz/leonida100/releases/download/latest/Leonida100.ipa"><img src="docs/download.png" height="54" alt="Download for iPhone"></a>

iOS 17 or later. No account, no ads, no tracking.

[Install](#install) &emsp; [What it does](#what-it-does) &emsp; [Report a mistake](#found-a-mistake)

</div>

https://github.com/user-attachments/assets/ff9fa3d6-34c9-4189-9efa-ec8cdd70c4bc

<p align="center"><sub>Starts muted. Not playing? <a href="https://github.com/user-attachments/assets/ff9fa3d6-34c9-4189-9efa-ec8cdd70c4bc">Open it here</a> or <a href="https://github.com/user-attachments/assets/e24ba040-84da-4208-96fb-c4ca156bcb9c">in German</a>.</sub></p>

<p align="center">
  <img src="docs/now.webp" width="32%" alt="What’s next? The next mission, where it starts and a warning that it is a point of no return">
  <img src="docs/mission.webp" width="32%" alt="What will I lose? A mission page that lists what you lose and what you keep">
  <img src="docs/map.webp" width="32%" alt="Where is it? The map of Leonida with the number of markers in each area">
  <img src="docs/progress.webp" width="32%" alt="How far am I? 13.4 percent done, 121 hours to go, and the checklist below">
  <img src="docs/trophies.webp" width="32%" alt="What’s left? Trophies by grade, and the ones within reach">
  <img src="docs/story.webp" width="32%" alt="Where was I? The missions along a road, with the current one marked">
</p>

<p align="center"><sub>Screens from Chapter 1. Map in the pictures: <a href="https://jeanropke.github.io/GTAVIMap/">GTAVIMap</a> by Jean Ropke.</sub></p>

## What it does

Leonida 100% covers all 35 lines of the game's 100% checklist, the 91 story missions and the 55 trophies.

- **Your next step.** The next mission, where it starts, what to finish first and which side quests are open. Already playing? Pick your last mission and the app catches up.
- **A warning in time.** Every point of no return lists what you lose and what you keep, and tells you when a separate save is worth it. Missed something anyway? Mark it: it leaves your plan but stays on record.
- **The whole map.** More than 19,000 markers in layers: collectibles, robberies, easter eggs, vehicles and more. Tick a find there, and your list, percentage and trophies follow.
- **Only what counts.** Each checklist line shows what is missing and what you can skip: 100 of the 125 flamingos are enough. **Fastest 100%** puts the quickest gains first.
- **Trophies that tick themselves** when they depend on your missions or counts, and a three-step way to platinum.
- **Choices without spoilers.** What each option leads to, a flowchart for every chapter and a plan for the best ending. Endings and later choices stay covered until you ask.
- **Safe and offline.** Undo, several playthroughs, automatic backups and export. The game data is part of the app; map areas and photos stay available once you have opened them.
- **Search and Ask.** One search finds everything. On iPhones with Apple Intelligence and iOS 26 or later, Ask answers questions about your playthrough, in English and on the device.

## Install

Leonida 100% is not in the App Store. The download is an unsigned IPA, the file format of iPhone apps: a sideloading tool signs it with your own Apple Account and installs it.

1. **Download** [Leonida100.ipa](https://github.com/LopeKinz/leonida100/releases/download/latest/Leonida100.ipa) (about 5 MB). Safari on the iPhone saves it to **Downloads** in the Files app.
2. **Install** it with a tool that signs IPA files, for example:
   - **From a Windows PC or Mac:** connect the iPhone, drop the file into [Sideloadly](https://sideloadly.io) and sign in with your Apple Account. Then trust the account in Settings > General > VPN & Device Management and turn on Developer Mode in Settings > Privacy & Security.
   - **On the iPhone, if you already use one of these:** in [LiveContainer](https://livecontainer.github.io/docs/installation) tap **+**, then **Install IPA File**. In [FlekDeck](https://github.com/flekstore/FlekDeck) open **Installer**, then **Import IPA**.
3. **Update** by installing the new IPA over the old one, with the same tool and the same Apple Account. Do not delete the app first: that deletes your progress. If LiveContainer or FlekDeck asks, choose the app you have, not **Install as new**.

> [!NOTE]
> With a free Apple Account, a sideloaded app runs for 7 days before it has to be signed again. That is [Apple's limit](https://developer.apple.com/help/account/basics/about-your-developer-account). Before you switch tools, use **Export a backup** in the app's settings.

## Is it safe?

- **You can check it.** The source code is public, and GitHub Actions builds every download from it. The [release notes](https://github.com/LopeKinz/leonida100/releases/tag/latest) name the commit.
- **It collects nothing.** No analytics, no third-party code. Your progress stays on your iPhone. The app only loads game data, map areas and photos, from [three servers](PRIVACY.md#what-the-app-downloads).
- **It leaves your game alone.** There is no link to your console or your Rockstar account. You tick things off yourself.

## Found a mistake?

In the app, open the **…** menu of a mission, an entry or a trophy and tap **Report a mistake**. The form opens with the name filled in; you need a free GitHub account. Or go there directly:

- [Missing or wrong game data](https://github.com/LopeKinz/leonida100-data/issues/new/choose)
- [Bugs and ideas for the app](https://github.com/LopeKinz/leonida100/issues/new/choose)

## Always up to date

All texts, lists and markers live as plain JSON in the public repository [leonida100-data](https://github.com/LopeKinz/leonida100-data). Once a day, a workflow there fetches the map markers, checks them and publishes what has changed.

The app looks for newer data every time it starts. Corrections arrive without a new install, and your ticks stay. If a download is incomplete or cannot be read, the app keeps the data it has.

## Build it yourself

You do not need a Mac: GitHub Actions builds every change. [CONTRIBUTING.md](CONTRIBUTING.md) shows how to build, check and preview the app.

## Credits

- Map, symbols, photos and most markers: [GTAVIMap](https://jeanropke.github.io/GTAVIMap/) by Jean Ropke. Its terms: "You may reuse the data collected by GTAVIMap, subject to the rights of the game's owners."
- More markers: [Open GTA 6 Map](https://github.com/fbritoferreira/gta6), © 2026 fbritoferreira and contributors, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changes: coordinates converted, markers that GTAVIMap already has removed, texts tidied.
- Missions, checklist, trophies and choices are put together from public guides. Each entry in the app links its sources.
- Music, voice and sound in the trailer were made with ElevenLabs.

## Disclaimer

This is an unofficial fan project. It is not affiliated with, endorsed by or sponsored by Rockstar Games or Take-Two Interactive. Grand Theft Auto and all related names, images and trademarks belong to their owners.
