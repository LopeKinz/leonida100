# Contributing

**Corrections to the game data help most,** and they need no Swift. All content is plain JSON in [leonida100-data](https://github.com/LopeKinz/leonida100-data). [Open an issue there](https://github.com/LopeKinz/leonida100-data/issues/new/choose) or change the file yourself: a check runs on every pull request, on your first one once it is approved. Leave the files in `data/map` alone, except `own-places.json`: the daily sync overwrites them. Report a wrong marker in an issue.

For the app, please [open an issue](https://github.com/LopeKinz/leonida100/issues/new/choose) before you start on something bigger.

## Build without a Mac

A change to the app or `project.yml` on `main` runs [`build-ipa.yml`](.github/workflows/build-ipa.yml). It fetches and checks the data, generates the Xcode project from [`project.yml`](project.yml) with XcodeGen, builds once on `macos-latest` with its newest Xcode and publishes the IPA as the `latest` release. Changes to the text files here or to `docs` build nothing.

In a fork, switch on GitHub Actions first. The build then ends up in the releases of your fork.

## Build on a Mac

You need Xcode 26 or later and [Homebrew](https://brew.sh).

```
git clone https://github.com/LopeKinz/leonida100 && cd leonida100
git clone https://github.com/LopeKinz/leonida100-data data-repo && mv data-repo/data data && rm -rf data-repo
brew install xcodegen && xcodegen generate
open Leonida100.xcodeproj
```

Code signing is off. For a real iPhone, delete the three lines that start with `CODE_SIGN` in [`project.yml`](project.yml), run `xcodegen generate` again and choose your team in Xcode under Signing & Capabilities.

## Checks that need no release

- `bash tools/logic/run.sh data` compiles the app's rules (missions, deadlines, trophies, percentages, saving) and runs them against the data you cloned into `data`, on any computer with Swift.
- `bash tools/logic/run.sh data --both-languages` runs the same executable with English and German interface strings. It checks localized trophy counters and the actual names and destinations in both data sets.
- `bash tools/logic/run.sh data --all-paths` also walks every reachable combination of story missions, checking deadlines, the recommended action and its map destination in German and English.
- Combine the flags to check both interfaces and the full story graph with one compilation. The full check includes consecutive recommendations and saved trips to open missions.
- Use **Actions → Preview in the simulator → Run workflow** when a full interface check is needed. [`preview.yml`](.github/workflows/preview.yml) runs only on request for the selected iPhone size and saves screenshots and an accessibility report. Ordinary pushes and IPA downloads do not start a simulator.
