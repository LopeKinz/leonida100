"""Writes prepared playthroughs for the preview run: python3 states.py <data folder> <output folder>"""
import json, pathlib, sys, uuid

data, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
load = lambda name: json.loads((data / name).read_text(encoding="utf-8"))
missions = sorted(load("missions.json")["missions"], key=lambda m: m["number"])
categories = load("checklist.json")["categories"]
items = {f.stem: json.loads(f.read_text(encoding="utf-8"))["items"] for f in (data / "items").glob("*.json")}


def state(name, story, share, missed=(), still_open=(), active=None):
    """The first `story` missions and about `share` of every category up to that chapter, without what was missed or is still open."""
    done, chapter = missions[:story], missions[min(story, len(missions) - 1)]["chapter"]
    checked, counts = {m["id"] for m in done}, {"story": len(done)}
    for c in categories:
        if c["id"] == "story" or (c.get("unlockChapter") or 0) > chapter:
            continue
        need, count = c["required"] if share >= 1 else int(c["required"] * share), 0
        for item in items.get(c["id"], []):
            if count >= need:
                break
            if item["id"] in missed or item["id"] in still_open:
                continue
            amount = item.get("amount") if item.get("amount") is not None else 1
            if amount and (item.get("chapter") or 0) <= chapter:
                checked.add(item["id"])
                count += amount
        counts[c["id"]] = max(count, need) if share >= 1 or c["id"] not in items else count
    profile = {"id": str(uuid.uuid4()).upper(), "name": "Playthrough 1", "checked": sorted(checked), "missed": sorted(missed), "counts": counts,
               "currentChapter": chapter, "created": "2026-12-01T20:00:00Z"}
    if active: profile["activeMissionID"] = active
    (out / f"{name}.json").write_text(json.dumps({"version": 1, "activeID": profile["id"], "profiles": [profile]}))


out.mkdir(parents=True, exist_ok=True)
state("chapter1", 19, 0.12)
state("ready", 4, 0)
state("active", 4, 0, active=missions[4]["id"])
state("chapter4", 66, 0.55)
# VC Baby is next: decisions and endings after it stay covered (testSpoilers).
state("chapter5", 86, 0.65)
state("storydone", len(missions), 0.7)
state("complete", len(missions), 1)
# Swamped has closed "Ring the Bell!", the rest was marked by hand (testMissed).
state("missed", 17, 0.12, missed=["optional-steal-the-scooter", "miss-mags-jason-house"], still_open=["optional-ring-the-bell"])
# All but the last mission of Chapter 1: ticking that one opens the recap (testStory).
state("chapter1-end", max(i for i, m in enumerate(missions) if m["chapter"] == 1), 0.12)

# One entry of every sort the entry screen has to cope with.
pick = lambda category, test=lambda i: True: next((i["id"] for i in items[category] if test(i)), None)
samples = [items["flamingos"][12]["id"], pick("optional", lambda i: i.get("availableUntil")), pick("optional", lambda i: i.get("after")),
           pick("cards", lambda i: i.get("layers")), pick("animals"), pick("weapons"), pick("hoops", lambda i: (i.get("amount") or 1) > 1), pick("races"),
           pick("hoops", lambda i: i["id"] == "hoops-hoop-34"), pick("stunts", lambda i: i["id"] == "stunts-stunt-jump-101")]
(out / "entries.txt").write_text("\n".join(s for s in samples if s))
print("states:", *sorted(p.name for p in out.glob("*.json")))
