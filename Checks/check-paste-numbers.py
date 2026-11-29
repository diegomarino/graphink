#!/usr/bin/env python3
"""Pasted numbers on the production importer under an es_ES and an en_US locale (#55).

Checks/PasteNumberChecks.m is linked from the exact production app objects into a windowless fixture
and run twice, with -AppleLocale es_ES and -AppleLocale en_US on its command line (and the number
symbols cleared there), so the Mac's own region settings are neither read nor changed. Under each:
"12.5" and "12,5" are decimals; "." or "," groups thousands only before groups of three digits;
currency, percent and negatives in parentheses; "1.234" follows its column, else the Mac; a column
that mixes "12.5" and "12,5" reads "1.234" the Mac's way and says so; #46's paste tables give the
same points; and Edit ▸ Paste (a real RSGraphView, no window, a private pasteboard) shows the note
in the status bar. The real application preference domains must be unchanged.

With --base-products (Debug products of another revision, such as main before this change; not in
CI), the fixture is also built model-only against that revision's GraphSketcherModel and this one's,
and both write what they make of numbers and tables written each Mac's way (corpus.json). The two
must agree except for the cases listed in EXPECTED_CHANGES, each of which was wrong before.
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
                                 epilog="Example: python3 Checks/check-paste-numbers.py --products /tmp/own/Debug/Products/Debug --objects /tmp/own/Debug/Intermediates/GraphSketcher.build/Debug/GraphSketcher.build/Objects-normal/arm64/Graphink.LinkFileList --output /tmp/paste-numbers-new")
parser.add_argument("--products", required=True, type=Path, help="Exact current-source Debug products")
parser.add_argument("--objects", required=True, type=Path, help="Matching Graphink.LinkFileList from that build")
parser.add_argument("--output", required=True, type=Path, help="Fresh owned evidence directory; existing paths refused")
parser.add_argument("--base-products", type=Path, help="Debug products of a base revision, for the corpus comparison")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = args.output.resolve()
if output.exists():
    parser.error("Output exists; choose a fresh evidence directory")
source = root / "Checks/PasteNumberChecks.m"
LOCALES = (("es_ES", ","), ("en_US", "."))
# Corpus entries that read differently from before, and why each was wrong. Nothing else may change.
EXPECTED_CHANGES = {
    ("es_ES", "tables", "Precio\n1.234\n5.678\n"):
        'a "." no longer separates values: one column of thousands, not two columns ("1" and "234")',
}


def fail(message):
    raise SystemExit("FAIL " + message)


def snapshot():
    result = {}
    for domain in ("com.diegomarino.Graphink", "com.diegomarino.Graphink.MacAppStore"):
        read = subprocess.run(["defaults", "export", domain, "-"], capture_output=True)
        result[domain] = [read.returncode, hashlib.sha256(read.stdout).hexdigest()]
        files = [Path.home() / "Library/Preferences" / (domain + ".plist"), Path.home() / "Library/Containers" / domain / "Data/Library/Preferences" / (domain + ".plist")]
        files += list((Path.home() / "Library/Preferences/ByHost").glob(domain + ".*.plist"))
        result[domain + ":files"] = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None for path in files}
    return result


def bundle(directory, products, model_only, objects=()):
    """Build the fixture into directory/PasteNumberChecks.app; returns its executable."""
    products = products.resolve()
    contents = directory / "PasteNumberChecks.app/Contents"
    (contents / "MacOS").mkdir(parents=True)
    if model_only:
        info = plistlib.loads((root / "GraphSketcher/App/Info.plist").read_bytes())
        info.update(OFControllerClass="OFController", CFBundleVersion="1", CFBundleShortVersionString="1.0", LSMinimumSystemVersion="26.0")
    else:
        shutil.copytree(products / "Graphink.app/Contents/Resources", contents / "Resources")
        info = plistlib.loads((products / "Graphink.app/Contents/Info.plist").read_bytes())
        info.update(OFControllerClass="AppController", NSQuitAlwaysKeepsWindows=False)
        (contents / "Frameworks").symlink_to(products)
    info.update(CFBundleExecutable="checks", CFBundleIdentifier="com.graphink.pastenumberchecks." + uuid.uuid4().hex)
    # Fixtures never declare document types, UTIs, URL schemes or services (Checks/check-fixture-bundles.py).
    for key in ("NSMainNibFile", "CFBundleDocumentTypes", "UTExportedTypeDeclarations", "UTImportedTypeDeclarations", "CFBundleURLTypes", "NSServices"):
        info.pop(key, None)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    command = ["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=26.0", "-fno-objc-arc", "-fblocks", "-DOMNI_BUILDING_FOR_MAC=1"]
    if model_only:
        command += ["-DPASTE_MODEL_ONLY=1", "-include", "Cocoa/Cocoa.h", "-include", str(root / "GraphSketcher/Model/GraphSketcherModel_Prefix.h")]
        frameworks = ("Cocoa", "GraphSketcherModel", "OmniBase", "OmniFoundation", "OmniAppKit")
    else:
        command += ["-include", str(root / "GraphSketcher/App/GraphSketcher_Prefix.h"), "-I", str(root / "GraphSketcher/App"), "-lxml2"]
        frameworks = ("Cocoa", "SystemConfiguration", "Carbon", "CoreText", "QuartzCore", "ImageIO", "OmniAppKit", "OmniBase", "OmniFoundation", "OmniInspector", "OmniUnzip", "OmniQuartz", "GraphSketcherModel")
    command += ["-F", str(products), "-Wl,-rpath," + str(products)]
    for framework in frameworks:
        command += ["-framework", framework]
    command += [str(source), *map(str, objects), "-o", str(contents / "MacOS/checks")]
    (directory / "compile-command.json").write_text(json.dumps(command, indent=2) + "\n")
    compiled = subprocess.run(command, capture_output=True)
    (directory / "compile.log").write_bytes(compiled.stdout + compiled.stderr)
    if compiled.returncode:
        fail("compilation failed; inspect " + str(directory / "compile.log"))
    receipt = {"bundle_id": info["CFBundleIdentifier"], "products": str(products),
               "source_sha": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(),
               "inputs": {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [source, *objects, products / "GraphSketcherModel.framework/GraphSketcherModel"]}}
    (directory / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    return contents / "MacOS/checks"


def run(executable, directory, locale, decimal, *extra):
    directory.mkdir(parents=True)
    # The locale is the fixture's own (argument domain), never the Mac's: its language too (macOS makes
    # the locale from the first language and the region), and an empty AppleICUNumberSymbols hides any
    # custom separators chosen in System Settings. The app has English text only.
    proc = subprocess.run([str(executable), str(directory), locale, decimal, *extra, "-AppleLocale", locale,
                           "-AppleICUNumberSymbols", "{}", "-AppleLanguages", f"({locale.split('_')[0]})", "-ApplePersistenceIgnoreState", "YES"],
                          capture_output=True, timeout=600)
    log = proc.stdout + proc.stderr
    (directory / "checks.log").write_bytes(log)
    if proc.returncode or any(marker in log for marker in (b"ASSERT failed", b"PRECONDITION failed", b"Assertion Failed:", b"Exception raised:", b"FAIL ")):
        print(log.decode(errors="replace"))
        fail(f"fixture under {locale}; inspect {directory}")
    return log, json.loads((directory / "corpus.json").read_text())


def objects_of(link_file_list):
    if not link_file_list.is_file():
        parser.error("Missing objects; first build this exact candidate")
    objects = [Path(line) for line in link_file_list.read_text().splitlines() if Path(line).name != "main.o"]
    if not objects or not all(path.is_file() for path in objects):
        parser.error("LinkFileList contains missing objects; use matching build products")
    return objects


output.mkdir(parents=True)
if not (args.products / "Graphink.app/Contents/Resources").is_dir():
    parser.error("No Graphink.app in --products")
before = snapshot()
executable = bundle(output / "app", args.products, False, objects_of(args.objects))
summary = {"locales": {}, "base": None}
for locale, decimal in LOCALES:
    log, _ = run(executable, output / "app" / locale, locale, decimal)
    text = log.decode(errors="replace")
    print(text, end="")
    for marker in (f"PASS locale {locale}", "PASS cells:", "PASS the ambiguous mixed column:", "PASS #46's paste tables", "PASS Edit ▸ Paste:", f"PASS paste numbers under {locale}"):
        if marker not in text:
            fail(f"{locale}: no '{marker}' line; inspect {output / 'app' / locale}")
    summary["locales"][locale] = [line for line in text.splitlines() if line.startswith("PASS")]

if args.base_products:
    changes = {}
    corpora = {}
    for name, products in (("head", args.products), ("base", args.base_products)):
        model = bundle(output / ("model-" + name), products, True)
        for locale, decimal in LOCALES:
            corpora[name, locale] = run(model, output / ("model-" + name) / locale, locale, decimal, "corpus")[1]
    compared = 0
    for locale, _ in LOCALES:
        head, base = corpora["head", locale], corpora["base", locale]
        for kind in ("cells", "tables"):
            if set(head[kind]) != set(base[kind]):
                fail(f"{locale}: the corpora list different {kind}")
            for key in head[kind]:
                compared += 1
                if head[kind][key] != base[kind][key]:
                    changes[locale, kind, key] = {"before": base[kind][key], "now": head[kind][key]}
    unexpected = {k: v for k, v in changes.items() if k not in EXPECTED_CHANGES}
    missing = [k for k in EXPECTED_CHANGES if k not in changes]
    (output / "corpus-changes.json").write_text(json.dumps([{"locale": k[0], "kind": k[1], "input": k[2], **v, "why": EXPECTED_CHANGES.get(k)} for k, v in changes.items()], indent=2, ensure_ascii=False) + "\n")
    if unexpected or missing:
        fail(f"numbers written the Mac's way read differently from {args.base_products}: unexpected {unexpected}, expected but unchanged {missing}")
    summary["base"] = {"products": str(args.base_products.resolve()), "compared": compared, "changed": len(changes)}
    print(f"PASS the Mac's own format: {compared} numbers and tables read as with {args.base_products} except {len(changes)} listed fix(es)")

after = snapshot()
(output / "preferences.json").write_text(json.dumps({"before": before, "after": after}, indent=2) + "\n")
if before != after:
    fail("the real application preference domains changed")
(output / "report.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
print("PASS paste numbers under es_ES and en_US; real application preference domains unchanged")
