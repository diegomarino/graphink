#!/usr/bin/env python3
"""Help ▸ Keyboard Shortcuts: the window lists exactly the menus' key equivalents, plus the canvas keys.

Links the exact production app objects into a fixture (Checks/KeyboardShortcutsChecks.m) that loads
the built MainMenu.nib. Windowless (always): the window's menu rows equal an independent walk of the
loaded menu (no missing, no extra, same glyphs), known shortcuts read as the menus show them, the
canvas keys are listed, search works; Help ▸ Keyboard Shortcuts sends openKeyboardShortcuts:. Then,
here: the rows equal the key equivalents written in MainMenu.xib; the method opens no file or URL; no
keyboard-shortcuts PDF ships or is in the project; and every shortcut the help book mentions
(⌘N, ⇧⌘T, ⌥↩…) is one the window lists, so the help cannot name a shortcut that no longer exists.
With --windows (Aqua session; GUI_CHECKS=1 in checks-products.sh) the window itself, loaded and never
shown: one instance, rows and headings, search and empty state, VoiceOver labels, Escape, light and
dark. The real application preference domains must be unchanged afterwards.
"""
import argparse
import base64
import html
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import uuid
import xml.etree.ElementTree as ET
import zipfile

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog="Example: python3 Checks/check-keyboard-shortcuts.py --products /tmp/own/Debug/Products/Debug --objects /tmp/own/Debug/Intermediates/GraphSketcher.build/Debug/GraphSketcher.build/Objects-normal/arm64/Graphink.LinkFileList --output /tmp/keyboard-shortcuts-new")
parser.add_argument("--products", required=True, type=Path, help="Exact current-source Debug products")
parser.add_argument("--objects", required=True, type=Path, help="Matching Graphink.LinkFileList from that build")
parser.add_argument("--output", required=True, type=Path, help="Fresh owned evidence directory; existing paths refused")
parser.add_argument("--windows", action="store_true", help="Also run the offscreen-window checks (needs an Aqua session)")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
products, output = args.products.resolve(), args.output.resolve()
if output.exists():
    parser.error("Output exists; choose a fresh evidence directory")
if not args.objects.is_file() or not (products / "Graphink.app/Contents/Resources").is_dir():
    parser.error("Missing objects/products; first build this exact candidate")
objects = [Path(line) for line in args.objects.read_text().splitlines() if Path(line).name != "main.o"]
if not objects or not all(path.is_file() for path in objects):
    parser.error("LinkFileList contains missing objects; use matching build products")
DOMAINS = ("com.diegomarino.Graphink", "com.diegomarino.Graphink.MacAppStore")


def fail(message):
    raise SystemExit("FAIL " + message)


def snapshot():
    result = {}
    for domain in DOMAINS:
        read = subprocess.run(["defaults", "export", domain, "-"], capture_output=True)
        result[domain] = [read.returncode, hashlib.sha256(read.stdout).hexdigest()]
        files = [Path.home() / "Library/Preferences" / (domain + ".plist"), Path.home() / "Library/Containers" / domain / "Data/Library/Preferences" / (domain + ".plist")]
        result[domain + ":files"] = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None for path in files}
    return result


def book_pages():
    return sorted((root / "GraphSketcher/App/English.lproj/Graphink Help").glob("*.html"))


def xib_rows(path):
    """(section, name path, glyphs) for every menu item with a key equivalent in MainMenu.xib."""
    rows = []

    def walk(menu, section, prefix):
        items = menu.find("items")
        for item in items.findall("menuItem") if items is not None else []:
            if item.get("isSeparatorItem") == "YES" or item.get("hidden") == "YES" or not item.get("title"):
                continue
            name = f"{prefix} ▸ {item.get('title')}" if prefix else item.get("title")
            key = item.get("keyEquivalent") or ""
            encoded = item.find("string[@key='keyEquivalent']")
            if encoded is not None:  # control characters are written base64-encoded
                key = base64.b64decode(encoded.text.strip() + "=" * (-len(encoded.text.strip()) % 4)).decode() if encoded.get("base64-UTF8") == "YES" else encoded.text
            special = {"\b": "⌫", "\x7f": "⌫", "\r": "↩", "\x1b": "⎋", "\t": "⇥"}
            if key:
                mask = item.find("modifierMask[@key='keyEquivalentModifierMask']")
                flags = {flag for flag in ("control", "option", "shift", "command") if mask is not None and mask.get(flag) == "YES"} if mask is not None else {"command"}
                if key.upper() != key.lower() and key == key.upper():
                    flags.add("shift")
                glyphs = "".join(glyph for flag, glyph in (("control", "⌃"), ("option", "⌥"), ("shift", "⇧"), ("command", "⌘")) if flag in flags)
                rows.append((section, name, glyphs + special.get(key, key.upper())))
            submenu = item.find("menu")
            if submenu is not None:
                walk(submenu, section, name)

    main = next(menu for menu in ET.parse(path).iter("menu") if menu.get("systemMenu") == "main")
    for top in main.find("items").findall("menuItem"):
        submenu = top.find("menu")
        if submenu is not None and top.get("hidden") != "YES":
            walk(submenu, top.get("title") or submenu.get("title"), None)
    return rows


# The source: the action shows the window and opens no file or URL; the PDF is gone from the project.
source = (root / "GraphSketcher/App/AppController.m").read_text()
method = source[source.index("- (IBAction)openKeyboardShortcuts:(id)sender;"):]
method = method[:method.index("\n}\n")]
if "RSKeyboardShortcutsWindowController sharedController" not in method or re.search(r"NSWorkspace|openFile|openURL|pathForResource", method):
    fail("openKeyboardShortcuts: must show the Keyboard Shortcuts window and open no file or URL")
project = (root / "GraphSketcher/App/GraphSketcher.xcodeproj/project.pbxproj").read_text()
if "Keyboard Shortcuts.pdf" in project or list((root / "GraphSketcher/App").rglob("*Keyboard Shortcuts*.pdf")):
    fail("the keyboard shortcuts PDF is still in the project or the source tree")
shipped = [path for path in (products / "Graphink.app").rglob("*") if path.suffix.lower() == ".pdf" and "keyboard" in path.name.lower()]
if shipped:
    fail(f"a keyboard shortcuts PDF ships: {shipped}")
print("PASS source: Help ▸ Keyboard Shortcuts shows the window and opens no file or URL; no shortcuts PDF in the project or the app")

output.mkdir(parents=True)
before = snapshot()
contents = output / "KeyboardShortcutsChecks.app/Contents"
(contents / "MacOS").mkdir(parents=True)
shutil.copytree(products / "Graphink.app/Contents/Resources", contents / "Resources")
info = plistlib.loads((products / "Graphink.app/Contents/Info.plist").read_bytes())
info.update(CFBundleExecutable="checks", CFBundleIdentifier="com.graphink.keyboardshortcutschecks." + uuid.uuid4().hex, OFControllerClass="AppController", NSQuitAlwaysKeepsWindows=False)
for key in ("NSMainNibFile", "CFBundleDocumentTypes", "UTExportedTypeDeclarations", "UTImportedTypeDeclarations", "CFBundleHelpBookFolder", "CFBundleHelpBookName"):
    info.pop(key, None)
(contents / "Info.plist").write_bytes(plistlib.dumps(info))
(contents / "Frameworks").symlink_to(products)
command = ["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=26.0", "-fno-objc-arc", "-fblocks", "-DOMNI_BUILDING_FOR_MAC=1",
           "-include", str(root / "GraphSketcher/App/GraphSketcher_Prefix.h"), "-I", str(root / "GraphSketcher/App"),
           "-F", str(products), "-Wl,-rpath," + str(products), "-lxml2"]
for framework in ("Cocoa", "SystemConfiguration", "Carbon", "CoreText", "QuartzCore", "OmniAppKit", "OmniBase", "OmniFoundation", "OmniInspector", "OmniUnzip", "OmniQuartz", "GraphSketcherModel"):
    command += ["-framework", framework]
fixture = root / "Checks/KeyboardShortcutsChecks.m"
command += [str(fixture), *map(str, objects), "-o", str(contents / "MacOS/checks")]
(output / "compile-command.json").write_text(json.dumps(command, indent=2) + "\n")
compiled = subprocess.run(command, capture_output=True)
(output / "compile.log").write_bytes(compiled.stdout + compiled.stderr)
if compiled.returncode:
    fail("compilation; inspect " + str(output / "compile.log"))


def run_fixture(mode):
    evidence = output / mode
    evidence.mkdir()
    run = subprocess.run([str(contents / "MacOS/checks"), str(evidence), mode, "-ApplePersistenceIgnoreState", "YES"], capture_output=True)
    log = run.stdout + run.stderr
    (evidence / "checks.log").write_bytes(log)
    print(log.decode(errors="replace"))
    if run.returncode or b"PASS keyboard shortcuts checks" not in log or any(m in log for m in (b"ASSERT failed", b"Assertion Failed:", b"Exception raised:", b"FAIL ")):
        fail(f"keyboard shortcuts checks ({mode}); inspect {evidence}")
    return evidence


evidence = run_fixture("windowless")
rows = json.loads((evidence / "rows.json").read_text())
window = {(row["section"], row["name"], row["keys"]) for row in rows["menu"]}
written = xib_rows(root / "GraphSketcher/App/English.lproj/MainMenu.xib")
if len(set(written)) != len(written) or window != set(written):
    fail(f"window rows vs MainMenu.xib: missing {sorted(set(written) - window)}, extra {sorted(window - set(written))}")
print(f"PASS MainMenu.xib: the window's {len(window)} menu rows are exactly the key equivalents written in MainMenu.xib")

# Each canvas row names the code it comes from: every handler exists; a double-click row's handlers
# read -clickCount; the tools a row names (or, if it names none, its section) are exactly the tools
# among its handlers, so a row can't claim a tool whose code doesn't do it.
app = root / "GraphSketcher/App"
TOOLS = {"Modify": "RSModifyTool", "Draw": "RSDrawTool", "Fill": "RSFillTool", "Text": "RSTextTool"}


def method_body(handler):
    cls, method = handler.split(" -")
    text = (app / f"{cls}.m").read_text()
    found = re.search(r"^- \([^)]*\)\s*" + re.escape(method.split(":")[0]) + r"\b[^\n]*\n(.*?)^}", text, re.S | re.M)
    if not found:
        fail(f"canvas row handler {handler} does not exist")
    return found.group(1)


def named_tools(text):
    return {cls for tool, cls in TOOLS.items() if re.search(rf"\b{tool}\b(?: and \w+)? [Tt]ools?\b|\b\w+ and {tool} [Tt]ools\b", text)}


for row in rows["canvas"]:
    handlers = row["handlers"]
    bodies = {handler: method_body(handler) for handler in handlers}
    if "double-click" in row["keys"].lower():
        lacking = [handler for handler, body in bodies.items() if "clickCount" not in body]
        if lacking:
            fail(f"canvas row {row['name']!r} is a double-click but {lacking} never reads clickCount")
    tools = {handler.split(" -")[0] for handler in handlers} & set(TOOLS.values())
    if tools:
        named = named_tools(row["name"]) or named_tools(row["section"])
        if named != tools:
            fail(f"canvas row {row['section']} / {row['name']!r} names tools {sorted(named)} but its handlers are in {sorted(tools)}")
print(f"PASS canvas rows: {len(rows['canvas'])} rows name existing handlers; double-click rows read clickCount; named tools match the handlers")

# Double-click does different things in each tool, so "any tool" or "double-click anywhere/anything"
# is always wrong somewhere.
ANY = re.compile(r"\bany tool\b|double-click(?:ing)? (?:anywhere|anything)", re.I)
claims = [path.name for path in [*book_pages(), root / "site/index.html"] if ANY.search(path.read_text())]
claims += [row["name"] for row in rows["canvas"] if ANY.search(row["name"] + " " + row["keys"])]


def document_text(path):
    """The graph XML of a .graphink (OPC zip) document, with the label text as written."""
    with zipfile.ZipFile(path) as package:
        return "\n".join(html.unescape(package.read(name).decode("utf-8", "replace")) for name in package.namelist() if name.endswith(".xml"))


# The welcome document (its source, the example and the copy the app opens) and the toolbar tooltips.
welcome = [root / "Examples/InitialFTUX/welcome-to-graphink.graphink", root / "GraphSketcher/App/Resources/NewFrom/Initial/welcome-to-graphink.graphink",
           products / "Graphink.app/Contents/Resources/NewFrom/Initial/welcome-to-graphink.graphink"]
if not all(path.is_file() for path in welcome):
    fail(f"welcome document missing: {[str(path) for path in welcome if not path.is_file()]}")
claims += [str(path.relative_to(root)) for path in welcome[:2] if ANY.search(document_text(path))]
claims += ["the built app's welcome document"] if ANY.search(document_text(welcome[2])) else []
claims += [f"layout.json: {found}" for found in ANY.findall((root / "Examples/InitialFTUX/layout.json").read_text().replace("\\n", " "))]
tooltips = dict(re.findall(r'^"([^"]+\.toolTip)" = "((?:[^"\\]|\\.)*)";', (root / "GraphSketcher/App/English.lproj/GraphToolbar.strings").read_text(), re.M))
if not tooltips:
    fail("no tooltips found in GraphToolbar.strings")
claims += [key for key, text in tooltips.items() if ANY.search(text)]
if claims:
    fail(f"'any tool' / 'double-click anywhere' claims in {claims}: say which tool")
# A tool's tooltip may mention double-click only if that tool handles double-clicks.
for key, text in tooltips.items():
    tool = TOOLS.get(key.removesuffix("Tool.toolTip"))
    if tool and re.search(r"double-click", text, re.I):
        handled = [method for method in ("-mouseDown:", "-mouseUp:") if re.search(r"^- \(void\)\s*" + method[1:-1] + r"\b", (app / f"{tool}.m").read_text(), re.M) and "clickCount" in method_body(f"{tool} {method}")]
        if not handled:
            fail(f"{key} mentions double-click, but {tool} never reads clickCount")
print(f"PASS no 'any tool' or 'double-click anywhere' claim in the window, the help book, the landing page, the welcome document (source, example, app) or the {len(tooltips)} toolbar tooltips; tool tooltips mention double-click only for tools that handle it")

# Every shortcut the help book names must be one the window lists.
listed = {row["keys"] for row in rows["menu"]}
for row in rows["canvas"]:
    listed |= set(re.findall(r"[⌃⌥⇧⌘]*[^\s,]+", row["keys"].replace(" or ", " ")))
token = re.compile(r"[⌃⌥⇧⌘]+(?:[A-Z0-9]|[=\-+';:?,./\\]|↩|⎋|⌫|⌦|⇥|←|→|↑|↓)")
book = root / "GraphSketcher/App/English.lproj/Graphink Help"
named = {}
for page in book_pages():
    for found in token.findall(page.read_text()):
        named.setdefault(found, page.name)
unknown = {key: page for key, page in named.items() if key not in listed}
if unknown:
    fail(f"the help book names shortcuts the window does not list: {unknown}")
if "Help ▸ Keyboard Shortcuts" not in (book / "Menucommands.html").read_text():
    fail("Menucommands.html must point to Help ▸ Keyboard Shortcuts")
print(f"PASS help book: all {len(named)} shortcuts it names are listed in the window; Menu Commands points to Help ▸ Keyboard Shortcuts")

if args.windows:
    run_fixture("windows")

after = snapshot()
if before != after:
    fail("the real application preference domains changed; inspect " + str(output))
print("PASS real application preference domains unchanged")
