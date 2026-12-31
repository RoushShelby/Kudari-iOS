"""Finds icons that iOS 13 doesn't have. They would be blank on the phone, and no simulator shows that.

Runs on a Mac, whose system files say when Apple added each one. Usage: check-symbols.py App-folder
"""
import pathlib
import plistlib
import re
import sys

LIST = "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist"
known = plistlib.loads(pathlib.Path(LIST).read_bytes())
since = {name: tuple(int(n) for n in known["year_to_release"][year]["iOS"].split(".")) for name, year in known["symbols"].items()}

used, late = 0, []
for path in sorted(pathlib.Path(sys.argv[1]).rglob("*.swift")):
    for number, line in enumerate(path.read_text().splitlines(), 1):
        for name in re.findall(r'"([a-z0-9.]+)"', line):
            if name in since:
                used += 1
                # A single word can be anything, such as a direction.
                if since[name] > (13, 6) and ("." in name or "systemName" in line):
                    late.append(f"{path}:{number}: error: {name} needs iOS {'.'.join(map(str, since[name]))}")
            elif re.search(rf'(systemName|icon): "{re.escape(name)}"', line):
                late.append(f"{path}:{number}: error: {name} isn't an Apple icon")
print(f"{used} icons checked")
if used < 50:
    sys.exit("Too few icons found. Has Apple's list moved?")
if late:
    sys.exit("\n".join(late))
