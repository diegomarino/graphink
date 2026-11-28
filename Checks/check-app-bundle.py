#!/usr/bin/env python3
"""What a built Graphink.app must and must not ship, read from the bundle's files.

- No Mach-O in the bundle binds AppKit's private NSAttributeDictionary class (`nm -m`): a strong
  bind to a private class fails at launch, before any code runs, if macOS drops it.
- No LinkBack (#39): no LinkBack.framework, no LinkBack key in Info.plist, and no file in the bundle
  that names LinkBack.
- Identity strings (#40): the copyright in Info.plist (shown by About Graphink and Get Info) and in
  the graphink helper's embedded Info.plist, CFBundleDevelopmentRegion `en`, and
  LSMinimumSystemVersion equal to the executables' deployment target (LC_BUILD_VERSION minos).

Works on Debug and Release products. Reads files and runs nm only; never launches Graphink.
"""
import argparse
import json
from pathlib import Path
import plistlib
import subprocess

MACHO_MAGICS = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"}
PRIVATE_CLASSES = ("NSAttributeDictionary",)
COPYRIGHT = "© 2026 Diego Mariño. Portions © 2003–2014 The Omni Group."

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--products", required=True, type=Path, help="Debug or Release products directory (contains Graphink.app)")
parser.add_argument("--output", required=True, type=Path, help="New evidence directory; existing paths are refused")
args = parser.parse_args()
app, output = (args.products / "Graphink.app").resolve(), args.output.resolve()
if output.exists():
    parser.error("--output exists; choose a new directory")
if not (app / "Contents/Info.plist").is_file():
    parser.error("--products must contain Graphink.app")
assert __debug__, "Assertions must be enabled; do not use Python -O"
output.mkdir(parents=True)


def machos():
    for path in sorted(p for p in app.rglob("*") if p.is_file() and not p.is_symlink()):
        with path.open("rb") as handle:
            if handle.read(4) in MACHO_MAGICS:
                yield path


binaries = list(machos())
names = {path.name for path in binaries}
assert {"Graphink", "graphink", "GraphSketcherModel"} <= names, f"Expected the app, the CLI helper and the model framework; found {sorted(names)}"
private = {}
for path in binaries:
    symbols = subprocess.run(["nm", "-m", str(path)], capture_output=True, text=True, check=True).stdout
    found = [line.strip() for line in symbols.splitlines() if any(f"_OBJC_CLASS_$_{name}" in line for name in PRIVATE_CLASSES)]
    if found:
        private[str(path.relative_to(app))] = found
assert not private, f"Binaries bind private AppKit classes: {private}"

info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
assert not (app / "Contents/Frameworks/LinkBack.framework").exists(), "LinkBack.framework is still embedded"
assert not [key for key in info if "linkback" in key.lower()], "Info.plist still has LinkBack keys"
named = [str(p.relative_to(app)) for p in sorted(app.rglob("*")) if "linkback" in p.name.lower()
         or (p.is_file() and not p.is_symlink() and b"linkback" in p.read_bytes().lower())]
assert not named, f"Bundle files name LinkBack: {named}"

def minos(path):
    lines = subprocess.run(["xcrun", "vtool", "-show-build", str(path)], capture_output=True, text=True, check=True).stdout.split()
    return lines[lines.index("minos") + 1]


def embedded_info(path):
    data = path.read_bytes()
    start = data.index(b"<?xml")
    return plistlib.loads(data[start:data.index(b"</plist>", start) + len(b"</plist>")])


main = app / "Contents/MacOS" / info["CFBundleExecutable"]
helper = embedded_info(app / "Contents/Helpers/graphink")
assert helper["CFBundleIdentifier"] == "com.diegomarino.Graphink.cli", helper["CFBundleIdentifier"]
target = minos(main)
identity = {"NSHumanReadableCopyright": info["NSHumanReadableCopyright"], "CFBundleGetInfoString": info["CFBundleGetInfoString"],
            "CFBundleDevelopmentRegion": info["CFBundleDevelopmentRegion"], "LSMinimumSystemVersion": info["LSMinimumSystemVersion"],
            "minos": target, "helper": {key: helper[key] for key in ("NSHumanReadableCopyright", "CFBundleDevelopmentRegion", "LSMinimumSystemVersion")}}
assert info["NSHumanReadableCopyright"] == COPYRIGHT, identity
assert info["CFBundleGetInfoString"].endswith(", " + COPYRIGHT), identity
assert info["CFBundleDevelopmentRegion"] == "en" and helper["CFBundleDevelopmentRegion"] == "en", identity
assert helper["NSHumanReadableCopyright"] == COPYRIGHT, identity
assert info["LSMinimumSystemVersion"] == helper["LSMinimumSystemVersion"] == target == minos(app / "Contents/Helpers/graphink"), identity
assert "Omni Group" not in json.dumps({k: v for k, v in info.items() if k not in ("NSHumanReadableCopyright", "CFBundleGetInfoString")}, default=str, ensure_ascii=False), "Other Info.plist strings name The Omni Group"

report = {"app": str(app), "binaries": [str(p.relative_to(app)) for p in binaries], "private_classes": list(PRIVATE_CLASSES),
          "linkback": "no framework, no Info.plist key, no file naming it", "identity": identity}
(output / "app-bundle.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
print(f"PASS: {len(binaries)} Mach-O files bind none of {', '.join(PRIVATE_CLASSES)}; no LinkBack anywhere in the bundle; identity strings current (minimum macOS {target})")
