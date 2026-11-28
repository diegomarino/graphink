#!/usr/bin/env python3
"""What a built Graphink.app must and must not ship, read from the bundle's files.

- No Mach-O in the bundle binds AppKit's private NSAttributeDictionary class (`nm -m`): a strong
  bind to a private class fails at launch, before any code runs, if macOS drops it.

Works on Debug and Release products. Reads files and runs nm only; never launches Graphink.
"""
import argparse
import json
from pathlib import Path
import subprocess

MACHO_MAGICS = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"}
PRIVATE_CLASSES = ("NSAttributeDictionary",)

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

report = {"app": str(app), "binaries": [str(p.relative_to(app)) for p in binaries], "private_classes": list(PRIVATE_CLASSES)}
(output / "app-bundle.json").write_text(json.dumps(report, indent=2) + "\n")
print(f"PASS: {len(binaries)} Mach-O files bind none of {', '.join(PRIVATE_CLASSES)}")
