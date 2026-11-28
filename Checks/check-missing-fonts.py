#!/usr/bin/env python3
"""Documents whose text uses fonts that aren't installed: keep their names, report them, replace them.

Links the exact production app objects into a fixture (Checks/MissingFontsChecks.m) that builds a
document from Examples/Templates/bar-chart.graphink with its axis titles in two families that cannot
exist and a category label in the bundled Kalam. Windowless (always): reopening and saving keeps the
family names, twice; a size change keeps them and an explicit font choice replaces them; the bar's
text names both families and the actual substitute; Replace Fonts changes every use in one undo step
named Replace Fonts that undo restores; every example document and a Sketch preset document (Kalam)
report no missing font. Then `graphink render` prints one stable warning line on stderr naming the
missing families (never Kalam), exits 0, and draws the fixture exactly like the same document with
the substitute named instead (nothing is drawn for a missing font); documents without missing fonts
print no warning. Edit > Font > Replace Fonts… ends the Font submenu (MainMenu.xib and the built nib) and
the window controller enables it only while a family is missing, also after Dismiss (windowless). With --windows (needs an Aqua session; GUI_CHECKS=1 in checks-products.sh), the
same fixture in a nib-loaded document window that is never shown: the bar above the canvas, its key
view loop, accessibility, light and dark appearance; the Style inspector's "(missing)" state; Replace,
undo, redo and Dismiss; Edit > Font > Replace Fonts… after Dismiss begins the sheet on the document window; no bar without missing
fonts. The real application preference domains must
be unchanged afterwards.
"""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import uuid

parser = argparse.ArgumentParser(description=__doc__, epilog="Example: python3 Checks/check-missing-fonts.py --products /tmp/own/Debug/Products/Debug --objects /tmp/own/Debug/Intermediates/GraphSketcher.build/Debug/GraphSketcher.build/Objects-normal/arm64/Graphink.LinkFileList --output /tmp/missing-fonts-new")
parser.add_argument("--products", required=True, type=Path, help="Exact current-source Debug products")
parser.add_argument("--objects", required=True, type=Path, help="Matching Graphink.LinkFileList from that build")
parser.add_argument("--output", required=True, type=Path, help="Fresh owned evidence directory; existing paths refused")
parser.add_argument("--windows", action="store_true", help="Also run the offscreen-window checks (needs an Aqua session)")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = args.output.resolve()
if output.exists():
    parser.error("Output exists; choose a fresh evidence directory")
source = root / "Checks/MissingFontsChecks.m"
products = args.products.resolve()
graphink = products / "Graphink.app/Contents/Helpers/graphink"
WARNING = "graphink render: warning: fonts not installed, drawn with a substitute: Graphink Missing Sans, Graphink Missing Serif"


def objects_of(link_file_list):
    if not link_file_list.is_file() or not (products / "Graphink.app/Contents/Resources").is_dir() or not graphink.is_file():
        parser.error("Missing objects/products; first build this exact candidate")
    objects = [Path(line) for line in link_file_list.read_text().splitlines() if Path(line).name != "main.o"]
    if not objects or not all(path.is_file() for path in objects):
        parser.error("LinkFileList contains missing objects; use matching build products")
    return objects


def snapshot():
    result = {}
    for domain in ("com.diegomarino.Graphink", "com.diegomarino.Graphink.MacAppStore"):
        read = subprocess.run(["defaults", "export", domain, "-"], capture_output=True)
        result[domain] = [read.returncode, hashlib.sha256(read.stdout).hexdigest()]
        preference_files = [Path.home() / "Library/Preferences" / (domain + ".plist"), Path.home() / "Library/Containers" / domain / "Data/Library/Preferences" / (domain + ".plist")]
        preference_files += list((Path.home() / "Library/Preferences/ByHost").glob(domain + ".*.plist"))
        result[domain + ":files"] = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None for path in preference_files}
    return result


def build(directory):
    objects = objects_of(args.objects)
    contents = directory / "MissingFontsChecks.app/Contents"
    (contents / "MacOS").mkdir(parents=True)
    shutil.copytree(products / "Graphink.app/Contents/Resources", contents / "Resources")
    info = plistlib.loads((products / "Graphink.app/Contents/Info.plist").read_bytes())
    info.update(CFBundleExecutable="checks", CFBundleIdentifier="com.graphink.missingfontschecks." + uuid.uuid4().hex, OFControllerClass="AppController", NSQuitAlwaysKeepsWindows=False)
    for key in ("NSMainNibFile", "CFBundleDocumentTypes", "UTExportedTypeDeclarations", "UTImportedTypeDeclarations"):
        info.pop(key, None)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    (contents / "Frameworks").symlink_to(products)
    command = ["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=12.0", "-fno-objc-arc", "-fblocks", "-DOMNI_BUILDING_FOR_MAC=1", "-include", str(root / "GraphSketcher/App/GraphSketcher_Prefix.h"), "-I", str(root / "GraphSketcher/App"), "-F", str(products), "-Wl,-rpath," + str(products), "-lxml2"]
    for framework in ("Cocoa", "SystemConfiguration", "Carbon", "CoreText", "QuartzCore", "OmniAppKit", "OmniBase", "OmniFoundation", "OmniInspector", "OmniUnzip", "OmniQuartz", "LinkBack", "GraphSketcherModel"):
        command += ["-framework", framework]
    command += [str(source), *map(str, objects), "-o", str(contents / "MacOS/checks")]
    (directory / "compile-command.json").write_text(json.dumps(command, indent=2) + "\n")
    receipt = {"bundle_id": info["CFBundleIdentifier"], "source_sha": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(), "inputs": {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [source, *objects]}}
    compiled = subprocess.run(command, capture_output=True)
    (directory / "compile.log").write_bytes(compiled.stdout + compiled.stderr)
    if compiled.returncode:
        raise SystemExit("Compilation failed; inspect " + str(directory / "compile.log"))
    receipt["executable_sha256"] = hashlib.sha256((contents / "MacOS/checks").read_bytes()).hexdigest()
    return contents / "MacOS/checks", receipt


def run_fixture(executable, mode, evidence):
    evidence.mkdir()
    run = subprocess.run([str(executable), str(evidence), mode, str(root), "-ApplePersistenceIgnoreState", "YES"], capture_output=True)
    log = run.stdout + run.stderr
    (evidence / "checks.log").write_bytes(log)
    print(log.decode(errors="replace"))
    failed = run.returncode or b"PASS missing fonts checks" not in log or any(marker in log for marker in (b"ASSERT failed", b"PRECONDITION failed", b"Assertion Failed:", b"Exception raised:", b"FAIL "))
    if failed:
        raise SystemExit("FAIL missing fonts checks (" + mode + "); inspect " + str(evidence))
    return log


def render(document, out):
    run = subprocess.run([str(graphink), "render", str(document), "-o", str(out)], capture_output=True, text=True)
    warnings = [line for line in run.stderr.splitlines() if line.startswith("graphink render:")]
    return run.returncode, warnings


# Edit ▸ Font ▸ Replace Fonts…: last in the Font submenu (the app has no Format menu; Line, Font and
# Spelling are Edit submenus), after a separator, sent up the responder chain (the front document's
# window controller validates and runs it), no shortcut; and in the MainMenu.nib this build compiled.
xib = (root / "GraphSketcher/App/English.lproj/MainMenu.xib").read_text()
font_menu = xib[xib.index('<menu key="submenu" title="Font" systemMenu="font" id="300">'):]
font_menu = font_menu[:font_menu.index('</menu>\n                            </menuItem>')]
item = re.search(r'<menuItem isSeparatorItem="YES" id="[^"]+"/>\s*<menuItem title="Replace Fonts…" id="[^"]+">\s*<connections>\s*<action selector="replaceMissingFonts:" target="-1" id="[^"]+"/>\s*</connections>\s*</menuItem>\s*</items>\s*$', font_menu)
if not item or xib.count('replaceMissingFonts:') != 1:
    raise SystemExit("FAIL MainMenu.xib: Edit > Font > Replace Fonts… must end the Font submenu and send replaceMissingFonts: to the first responder")
nibs = [path for path in (products / "Graphink.app/Contents/Resources").rglob("*") if path.is_file() and "MainMenu.nib" in path.parts[-2:] + (path.name,)]
if not nibs or not any(b"replaceMissingFonts:" in path.read_bytes() and "Replace Fonts…".encode() in path.read_bytes() for path in nibs):
    raise SystemExit("FAIL the built MainMenu.nib has no Replace Fonts… item sending replaceMissingFonts:")
print("PASS menu: Edit > Font > Replace Fonts... ends the Font submenu in MainMenu.xib and the built MainMenu.nib, sent to the first responder")

output.mkdir(parents=True)
before = snapshot()
executable, receipt = build(output)
required = [b"PASS fixture:", b"PASS open:", b"PASS reopen and save:", b"PASS edits:", b"PASS bar text:", b"PASS menu validation:", b"PASS replace fonts:", b"PASS no missing fonts:"]
log = run_fixture(executable, "windowless", output / "windowless")
if not all(marker in log for marker in required):
    raise SystemExit("FAIL missing fonts checks: a windowless step did not report")
fixture, control = output / "windowless/missing-fonts.graphink", output / "windowless/control.graphink"

# graphink render: one stable stderr line naming the missing families, exit 0, the same pixels as the
# document that names the substitute instead; no line for documents whose fonts are installed.
cli = output / "cli"
cli.mkdir()
status, warnings = render(fixture, cli / "missing-fonts.png")
if status != 0 or warnings != [WARNING] or not (cli / "missing-fonts.png").is_file():
    raise SystemExit(f"FAIL graphink render of the fixture: exit {status}, stderr lines {warnings}")
status, warnings = render(output / "windowless/resaved-twice.graphink", cli / "resaved.png")
if status != 0 or warnings != [WARNING]:
    raise SystemExit(f"FAIL graphink render of the saved fixture: exit {status}, stderr lines {warnings}")
status, warnings = render(control, cli / "control.png")
if status != 0 or warnings:
    raise SystemExit(f"FAIL graphink render of the control: exit {status}, stderr lines {warnings}")
if (cli / "missing-fonts.png").read_bytes() != (cli / "control.png").read_bytes():
    raise SystemExit("FAIL the fixture's PNG differs from the control's: something is drawn for a missing font")
print("PASS graphink render: '" + WARNING + "' on stderr, exit 0, drawn exactly as with the substitute named")
documents = sorted(path for path in (root / "Examples").rglob("*.graphink")) + [output / "windowless/sketch.graphink"]
for index, document in enumerate(documents):
    status, warnings = render(document, cli / f"plain-{index}.png")
    if status != 0 or warnings:
        raise SystemExit(f"FAIL graphink render of {document}: exit {status}, stderr lines {warnings}")
    (cli / f"plain-{index}.png").unlink()
print(f"PASS graphink render: no warning for {len(documents)} documents without missing fonts (every example and a Sketch document in Kalam)")

if args.windows:
    log = run_fixture(executable, "windows", output / "windows")
    required = [b"PASS bar:", b"PASS inspector:", b"PASS sheet layout:", b"PASS replace fonts in the window:", b"PASS dismiss:", b"PASS replace fonts from the menu:", b"PASS no bar for a document without missing fonts"]
    if not all(marker in log for marker in required):
        raise SystemExit("FAIL missing fonts checks: a window step did not report")

after = snapshot()
receipt.update(preferences_before=before, preferences_after=after, windows=args.windows)
(output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
if before != after:
    raise SystemExit("FAIL the real application preference domains changed; inspect " + str(output))
print("PASS real application preference domains unchanged")
