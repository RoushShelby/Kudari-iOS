"""Compares what the app had saved before and after an update. Usage: update-check.py before after"""
import json
import pathlib
import plistlib
import sys

before, after = (pathlib.Path(p) for p in sys.argv[1:])
problems = []


def read(root, name):
    return json.loads((root / "files" / name).read_text())


def check(what, old, new):
    print(f"{what}: {len(old)} before, {len(new)} after")
    if not old:
        problems.append(f"The old version saved no {what}, so this proves nothing")
    if old != new:
        problems.append(f"The {what} changed:\n  {str(old)[:600]}\n  {str(new)[:600]}")


def trips(root):
    return {p.name: json.loads(p.read_text()) for p in (root / "files" / "trips").glob("*.trip")}


def only(entries, keys):
    return {e["id"]: {k: e.get(k) for k in keys} for e in entries}


check("drives", trips(before), trips(after))
# Newer versions add fields, so only the old ones are compared.
old, new = read(before, "garage/garage.json"), read(after, "garage/garage.json")
fields = sorted({k for car in old["cars"] for k in car})
check("cars", only(old["cars"], fields), only(new["cars"], fields))
if old["activeCarId"] != new["activeCarId"]:
    problems.append("Another car is active")
photo = "files/garage/PHOTO-CAR.jpg"
if (before / photo).read_bytes() != (after / photo).read_bytes():
    problems.append("The car's photo changed")
if not next(c for c in new["cars"] if c["id"] == "PHOTO-CAR").get("photoFirst", True):
    problems.append("The photo car no longer shows its photo")
old, new = read(before, "stages/stages.json"), read(after, "stages/stages.json")
fields = sorted({k for stage in old for k in stage})
check("stages", only(old, fields), only(new, fields))
settings = [plistlib.loads((root / "settings.plist").read_bytes()) for root in (before, after)]
print("Settings before:", sorted(settings[0]))
for key in ("mapLook", "timeStagesOverLimit"):
    if key not in settings[0] or settings[0][key] != settings[1].get(key):
        problems.append(f"The setting {key} changed: {settings[0].get(key)} to {settings[1].get(key)}")
unreadable = [str(p) for p in after.rglob("*.unreadable")]
if unreadable:
    problems.append(f"Files the new version couldn't read: {unreadable}")

if problems:
    sys.exit("\n".join(problems))
print("Everything is still there.")
