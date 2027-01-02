#!/bin/bash
# Compiles the app's rules (Leonida100/Model and the order of the lists) with the checks in main.swift and runs them against real data.
# Works wherever swiftc does, no Xcode needed:   tools/logic/run.sh ../leonida100-data/data
set -e
cd "$(dirname "$0")/../.."
export MIMALLOC_DISABLE_REDIRECT=1  # the Windows toolchain does not start without it on Insider builds
OUT=$(mktemp -d)
cp -R Leonida100/de.lproj "$OUT/"
# Parse the shared model once, with optimization only for the exhaustive story walk.
optimization=-Onone
for option in "$@"; do
    if [[ "$option" == --all-paths ]]; then optimization=-O; fi
done
swiftc -swift-version 5 -whole-module-optimization "$optimization" Leonida100/Model/{Language,Content,GameData,Glitches,ChapterPlan,PlayerGoal,CodeBook,MissionGuide,MissionParts,Playthrough,ProgressStore,StoryRoute}.swift Leonida100/Features/Progress/CategoryLister.swift \
    Leonida100/App/Routes.swift Leonida100/Map/{MarkerField,MapOverview}.swift Leonida100/Features/{Ask/AskFacts,Search/SearchIndex,Trophies/TrophyState}.swift \
    tools/logic/*.swift -o "$OUT/logic.exe"
if [[ " $* " == *" --both-languages "* ]]; then
    "$OUT/logic.exe" "$@" -appLanguage en
    # The first run already walks the story graph with both data sets.
    "$OUT/logic.exe" "$1" -appLanguage de
else
    "$OUT/logic.exe" "$@"
fi
