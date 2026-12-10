#!/usr/bin/env python3
"""Regenerate the screenshots of Graphink Help from a Debug build.

Links the objects of an exact current-source Debug build into a throwaway fixture app
(tools/help/HelpScreenshots.m), which opens documents as untitled copies into nib-loaded windows
that are never shown and draws each view into a 2x PNG in the light appearance. Nothing is captured
from the screen; it needs an Aqua session (a logged-in Mac), like the GUI_CHECKS=1 product checks.

With --install the images replace those in the help book's images/ folder (with the app icon from
site/assets/brand/app-icon-256.png as icon.png). Then run tools/site/manual/build.py to refresh
site/manual/, and tools/help/build-index.sh to refresh the help index.

The real application preference domains must be unchanged afterwards.
"""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import uuid

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog="Example: python3 tools/help/capture-screenshots.py --products /private/tmp/own/Debug/Products/Debug --objects /private/tmp/own/Debug/Intermediates/GraphSketcher.build/Debug/GraphSketcher.build/Objects-normal/arm64/Graphink.LinkFileList --output /private/tmp/help-shots --install")
parser.add_argument("--products", required=True, type=Path, help="Exact current-source Debug products")
parser.add_argument("--objects", required=True, type=Path, help="Matching Graphink.LinkFileList from that build")
parser.add_argument("--output", required=True, type=Path, help="Fresh directory for the fixture and the images; existing paths refused")
parser.add_argument("--install", action="store_true", help="Copy the images into the help book")
parser.add_argument("--press", action="store_true", help="Draw the whole windows for tools/site/press instead of the help images")
args = parser.parse_args()
if args.press and args.install:
    parser.error("--press images are not help images; --install does not apply")
root = Path(__file__).resolve().parents[2]
book_images = root / "GraphSketcher/App/English.lproj/Graphink Help/images"
products, output = args.products.resolve(), args.output.resolve()
if output.exists():
    parser.error("--output exists; choose a fresh directory")
if not args.objects.is_file() or not (products / "Graphink.app/Contents/Resources").is_dir():
    parser.error("Missing objects/products; first build this exact candidate")
objects = [Path(line) for line in args.objects.read_text().splitlines() if Path(line).name != "main.o"]
if not objects or not all(path.is_file() for path in objects):
    parser.error("LinkFileList contains missing objects; use matching build products")
DOMAINS = ("com.diegomarino.Graphink", "com.diegomarino.Graphink.MacAppStore")


def snapshot():
    result = {}
    for domain in DOMAINS:
        read = subprocess.run(["defaults", "export", domain, "-"], capture_output=True)
        result[domain] = [read.returncode, hashlib.sha256(read.stdout).hexdigest()]
        files = [Path.home() / "Library/Preferences" / (domain + ".plist"), Path.home() / "Library/Containers" / domain / "Data/Library/Preferences" / (domain + ".plist")]
        result[domain + ":files"] = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None for path in files}
    return result


output.mkdir(parents=True)
before = snapshot()
contents = output / "HelpScreenshots.app/Contents"
(contents / "MacOS").mkdir(parents=True)
shutil.copytree(products / "Graphink.app/Contents/Resources", contents / "Resources")
# The install window names the helper inside this bundle; give it one, as in the app.
(contents / "Helpers").mkdir()
shutil.copy2(products / "Graphink.app/Contents/Helpers/graphink", contents / "Helpers/graphink")
info = plistlib.loads((products / "Graphink.app/Contents/Info.plist").read_bytes())
info.update(CFBundleExecutable="screenshots", CFBundleIdentifier="com.graphink.helpscreenshots." + uuid.uuid4().hex, OFControllerClass="AppController", NSQuitAlwaysKeepsWindows=False)
for key in ("NSMainNibFile", "CFBundleDocumentTypes", "UTExportedTypeDeclarations", "UTImportedTypeDeclarations", "CFBundleHelpBookFolder", "CFBundleHelpBookName"):
    info.pop(key, None)
(contents / "Info.plist").write_bytes(plistlib.dumps(info))
(contents / "Frameworks").symlink_to(products)
command = ["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=26.0", "-fno-objc-arc", "-fblocks", "-DOMNI_BUILDING_FOR_MAC=1",
           "-include", str(root / "GraphSketcher/App/GraphSketcher_Prefix.h"), "-I", str(root / "GraphSketcher/App"),
           "-F", str(products), "-Wl,-rpath," + str(products), "-lxml2"]
for framework in ("Cocoa", "SystemConfiguration", "Carbon", "CoreText", "QuartzCore", "OmniAppKit", "OmniBase", "OmniFoundation", "OmniInspector", "OmniUnzip", "OmniQuartz", "GraphSketcherModel"):
    command += ["-framework", framework]
source = root / "tools/help/HelpScreenshots.m"
command += [str(source), *map(str, objects), "-o", str(contents / "MacOS/screenshots")]
(output / "compile-command.json").write_text(json.dumps(command, indent=2) + "\n")
compiled = subprocess.run(command, capture_output=True)
(output / "compile.log").write_bytes(compiled.stdout + compiled.stderr)
if compiled.returncode:
    raise SystemExit("Compilation failed; inspect " + str(output / "compile.log"))
images = output / "images"
images.mkdir()
run = subprocess.run([str(contents / "MacOS/screenshots"), str(images), str(root), *(["--press"] if args.press else []), "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"], capture_output=True)
log = run.stdout + run.stderr
(output / "screenshots.log").write_bytes(log)
print(log.decode(errors="replace"))
after = snapshot()
if before != after:
    raise SystemExit("FAIL the real application preference domains changed; inspect " + str(output))
if run.returncode or b"PASS help screenshots" not in log or any(m in log for m in (b"ASSERT failed", b"Assertion Failed:", b"Exception raised:", b"FAIL ")):
    raise SystemExit("FAIL help screenshots; inspect " + str(output / "screenshots.log"))
if not args.press:
    shutil.copy2(root / "site/assets/brand/app-icon-256.png", images / "icon.png")
total = sum(path.stat().st_size for path in images.glob("*.png"))
print(f"{len(list(images.glob('*.png')))} images, {total / 1024:.0f} KiB, in {images}")
if args.install:
    book_images.mkdir(exist_ok=True)
    for old in book_images.glob("*.png"):
        old.unlink()
    for image in sorted(images.glob("*.png")):
        shutil.copy2(image, book_images / image.name)
    print("Installed into", book_images)
print("PASS real application preference domains unchanged")
