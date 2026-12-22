# Contributing

**Corrections to the game data help most,** and they need no Swift. All content is plain JSON in [leonida100-data](https://github.com/LopeKinz/leonida100-data). [Open an issue there](https://github.com/LopeKinz/leonida100-data/issues/new/choose) or change the file yourself: a check runs on every pull request.

For the app, please [open an issue](https://github.com/LopeKinz/leonida100/issues/new/choose) before you start on something bigger.

## Build without a Mac

A push to `main` runs [`build-ipa.yml`](.github/workflows/build-ipa.yml). It fetches and checks the data, generates the Xcode project from [`project.yml`](project.yml) with XcodeGen, builds with the newest Xcode and publishes the IPA as the `latest` release. Changes to the text files here or to `docs` build nothing.

In a fork, switch on GitHub Actions first. The build then ends up in the releases of your fork.

## Build on a Mac

You need Xcode 26 or later.

```
git clone https://github.com/LopeKinz/leonida100 && cd leonida100
git clone https://github.com/LopeKinz/leonida100-data data-repo && mv data-repo/data data && rm -rf data-repo
brew install xcodegen && xcodegen generate
open Leonida100.xcodeproj
```

Code signing is off in the project. For a real iPhone, turn it on and choose your team.

## Checks that need no release

- `tools/logic/run.sh <data folder>` compiles the app's rules (missions, deadlines, trophies, percentages, saving) and runs them against the real data, on any computer with Swift.
- [`preview.yml`](.github/workflows/preview.yml) walks through the app in the simulator on two iPhone sizes. It keeps pictures of the main screens and an accessibility report, and publishes nothing. Start it by hand or push to the branch `preview`.
