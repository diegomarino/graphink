#!/usr/bin/env python3
"""Graphink Help as the built app ships it (Help ▸ Graphink Help).

- Info.plist's CFBundleHelpBookFolder and CFBundleHelpBookName are "Graphink Help", the folder is in
  Resources/English.lproj with a top.html whose AppleTitle is the book name, and no older help
  folder (GraphSketcher Help, HelpImages) ships.
- The built folder is byte-identical to the source folder.
- No placeholder page ("Forthcoming", Afterword) and no external GraphSketcher site; "GraphSketcher"
  appears only in the credit and in the notes about GraphSketcher's documents.
- Every help anchor the app's code opens (setHelpAnchor:, openHelpAnchor:) is in the index.
- Both search indexes (.helpindex and .cshelpindex) list the same pages and anchors as a fresh
  hiutil index of the source (hiutil output is not byte-reproducible, so contents are compared);
  rerun tools/help/build-index.sh when this fails.

Needs Debug or Release products and /usr/bin/hiutil (macOS); no app launch.
"""
import argparse
import filecmp
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--products", required=True, type=Path, help="Products directory holding Graphink.app")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
app = args.products.resolve() / "Graphink.app"
source = root / "GraphSketcher/App/English.lproj/Graphink Help"
NAME = "Graphink Help"
failures = []


def check(condition, message):
    if not condition:
        failures.append(message)
    return condition


info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
check(info.get("CFBundleHelpBookFolder") == NAME and info.get("CFBundleHelpBookName") == NAME,
      f"Info.plist help keys: {info.get('CFBundleHelpBookFolder')!r}, {info.get('CFBundleHelpBookName')!r}")
resources = app / "Contents/Resources"
built = resources / "English.lproj" / NAME
check((built / "top.html").is_file(), f"{built}/top.html is missing")
check(not (resources / "English.lproj/GraphSketcher Help").exists() and not (resources / "HelpImages").exists(),
      "an older help folder (GraphSketcher Help or HelpImages) ships")
if (built / "top.html").is_file():
    top = (built / "top.html").read_text()
    check(f'<meta name="AppleTitle" content="{NAME}">' in top, "top.html has no AppleTitle meta naming the book")

    def differences(comparison, prefix=""):
        found = [prefix + name for name in comparison.left_only + comparison.right_only + comparison.diff_files + comparison.funny_files]
        for name, sub in comparison.subdirs.items():
            found += differences(sub, prefix + name + "/")
        return found
    comparison = filecmp.dircmp(source, built, ignore=[".DS_Store"])
    diff = differences(comparison)
    # dircmp compares shallowly (size and time); compare every file's bytes too.
    for path in source.rglob("*"):
        if path.is_file() and path.name != ".DS_Store":
            other = built / path.relative_to(source)
            if other.is_file() and path.read_bytes() != other.read_bytes():
                diff.append(str(path.relative_to(source)))
    check(not diff, f"the built help differs from the source: {sorted(set(diff))}")

pages = {path.name: path.read_text() for path in source.glob("*.html")}
check("Afterword.html" not in pages, "Afterword.html is back")
# The credit (GraphSketcher, OmniGraphSketcher) and the notes about GraphSketcher's documents.
ALLOWED = ("continues GraphSketcher", "Group as OmniGraphSketcher", "GraphSketcher's <code>.ograph</code>", "GraphSketcher's older format")
for name, text in sorted(pages.items()):
    check("Forthcoming" not in text, f"{name}: placeholder text")
    check("graphsketcher.com" not in text.lower(), f"{name}: links to graphsketcher.com")
    remaining = text
    for phrase in ALLOWED:
        remaining = remaining.replace(phrase, "")
    check("graphsketcher" not in remaining.lower(), f"{name}: says GraphSketcher outside the credit and the .ograph note")

code_anchors = set()
for path in (root / "GraphSketcher/App").rglob("*.m"):
    code_anchors |= set(re.findall(r'(?:setHelpAnchor|openHelpAnchor):\s*@"([^"]+)"', path.read_text(errors="replace")))
check(code_anchors, "found no help anchors in the app's code (the pattern is out of date)")


def listing(kind, index, flag):
    run = subprocess.run(["/usr/bin/hiutil", "-I", kind, flag, "-f", str(index)], capture_output=True, text=True)
    check(run.returncode == 0, f"hiutil {flag} {index.name}: {run.stderr.strip()}")
    return sorted(line.strip() for line in run.stdout.splitlines() if line.strip())


with tempfile.TemporaryDirectory() as temporary:
    for kind, suffix, extra in (("lsm", ".helpindex", []), ("corespotlight", ".cshelpindex", ["-l", "en"])):
        committed = built / (NAME + suffix)
        if not check(committed.is_file(), f"{committed.name} is missing from the built help"):
            continue
        fresh = Path(temporary) / (NAME + suffix)
        made = subprocess.run(["/usr/bin/hiutil", "-I", kind, "-C", "-a", "-s", "en", *extra, "-f", str(fresh), str(source)], capture_output=True, text=True)
        check(made.returncode == 0, f"hiutil could not index the source: {made.stderr.strip()}")
        for flag, what in (("-F", "pages"), ("-A", "anchors")):
            ours, theirs = listing(kind, committed, flag), listing(kind, fresh, flag)
            check(ours == theirs, f"{committed.name} {what} are out of date; run tools/help/build-index.sh (missing {sorted(set(theirs) - set(ours))}, stale {sorted(set(ours) - set(theirs))})")
        anchors = set(listing(kind, committed, "-A"))
        check(code_anchors <= anchors, f"{committed.name} lacks anchors the app opens: {sorted(code_anchors - anchors)}")

if failures:
    for failure in failures:
        print("FAIL " + failure)
    raise SystemExit(1)
print(f"PASS help book: {len(pages)} pages named {NAME!r} in the built app, byte-identical to the source; "
      f"no placeholder or old site; indexes current; anchors the app opens: {', '.join(sorted(code_anchors))}")
