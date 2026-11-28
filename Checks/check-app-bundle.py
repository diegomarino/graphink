#!/usr/bin/env python3
"""What a built Graphink.app must and must not ship, read from the bundle's files.

- No Mach-O in the bundle binds AppKit's private NSAttributeDictionary class (`nm -m`): a strong
  bind to a private class fails at launch, before any code runs, if macOS drops it.
- No LinkBack (#39): no LinkBack.framework, no LinkBack key in Info.plist, and no file in the bundle
  that names LinkBack.
- Identity strings (#40): the copyright in Info.plist (shown by About Graphink and Get Info) and in
  the graphink helper's embedded Info.plist, CFBundleDevelopmentRegion `en`, and
  LSMinimumSystemVersion and every Mach-O's deployment target (LC_BUILD_VERSION minos) 26.0.
- Privacy (#41): Contents/Resources/PrivacyInfo.xcprivacy passes `plutil -lint`, declares no
  tracking and no collected data, and exactly the required-reason API categories below; and
  ITSAppUsesNonExemptEncryption is false. A binary that imports a boot-time or disk-space API
  (mach_absolute_time, statfs, statvfs and their f- forms) or names systemUptime or activeInputModes
  fails, since the manifest does not declare those categories.
- No Interface Builder source (#45): no designable.nib anywhere, and every compiled nib, the app's and
  the Omni frameworks', is one flattened file (patch 0005, IBC_FLATTEN_NIBS = YES).
- No NSError replacement (#31): OmniBase carries none of the strings of the -[NSError
  initWithDomain:code:userInfo:] replacement that patch 0008 removed (it crashed when another thread
  created an error while it was being installed). Checks/check-launch-swizzles.py checks it at run time.

Works on Debug and Release products. Reads files and runs nm only; never launches Graphink.
"""
import argparse
import json
from pathlib import Path
import plistlib
import subprocess

MACHO_MAGICS = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"}
PRIVATE_CLASSES = ("NSAttributeDictionary",)
# Category -> reasons, from Apple's "NSPrivacyAccessedAPIType" documentation. UserDefaults: the app's
# own defaults. FileTimestamp: NSFileModificationDate, NSURL*DateKey and stat/lstat/fstat on files in
# the container (C617.1) and on documents the person opened (3B52.1). No DiskSpace: OmniGroup patch
# 0007 removed the only statfs use, so no binary may import a disk-space API.
PRIVACY_APIS = {"NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"],
                "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1", "3B52.1"]}
UNDECLARED = {"_mach_absolute_time": "SystemBootTime", "_statfs": "DiskSpace", "_statvfs": "DiskSpace",
              "_fstatfs": "DiskSpace", "_fstatvfs": "DiskSpace", "_statfs64": "DiskSpace", "_fstatfs64": "DiskSpace"}
UNDECLARED_SELECTORS = {b"\0systemUptime\0": "SystemBootTime", b"\0activeInputModes\0": "ActiveKeyboards"}
MINIMUM_MACOS = "26.0"
# Strings only the removed NSError replacement had: its defaults key and its backtrace/log message.
NSERROR_REPLACEMENT_STRINGS = (b"OBLogErrorCreations", b"Error created", b"_replacement_initWithDomain_code_userInfo")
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
assert info["LSMinimumSystemVersion"] == helper["LSMinimumSystemVersion"] == target == MINIMUM_MACOS, identity
old_minos = {str(p.relative_to(app)): minos(p) for p in binaries if minos(p) != MINIMUM_MACOS}
assert not old_minos, f"Binaries not built for macOS {MINIMUM_MACOS}: {old_minos}"
assert "Omni Group" not in json.dumps({k: v for k, v in info.items() if k not in ("NSHumanReadableCopyright", "CFBundleGetInfoString")}, default=str, ensure_ascii=False), "Other Info.plist strings name The Omni Group"

manifest = app / "Contents/Resources/PrivacyInfo.xcprivacy"
assert manifest.is_file(), "No privacy manifest in Contents/Resources"
subprocess.run(["plutil", "-lint", str(manifest)], check=True, capture_output=True)
privacy = plistlib.loads(manifest.read_bytes())
assert privacy["NSPrivacyTracking"] is False and privacy["NSPrivacyTrackingDomains"] == [] and privacy["NSPrivacyCollectedDataTypes"] == [], privacy
declared = {entry["NSPrivacyAccessedAPIType"]: entry["NSPrivacyAccessedAPITypeReasons"] for entry in privacy["NSPrivacyAccessedAPITypes"]}
assert len(declared) == len(privacy["NSPrivacyAccessedAPITypes"]) and declared == PRIVACY_APIS, declared
assert set(privacy) == {"NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes", "NSPrivacyAccessedAPITypes"}, sorted(privacy)
assert info["ITSAppUsesNonExemptEncryption"] is False, "ITSAppUsesNonExemptEncryption must be false"
undeclared = {}
for path in binaries:
    imports = subprocess.run(["nm", "-u", str(path)], capture_output=True, text=True, check=True).stdout.split()
    found = [UNDECLARED[s] + ":" + s for s in imports if s in UNDECLARED]
    data = path.read_bytes()
    found += [category + ":" + needle.strip(b"\0").decode() for needle, category in UNDECLARED_SELECTORS.items() if needle in data]
    if found:
        undeclared[str(path.relative_to(app))] = found
assert not undeclared, f"Required-reason APIs the manifest does not declare: {undeclared}"

designable = [str(p.relative_to(app)) for p in app.rglob("designable.nib")]
assert not designable, f"Bundle ships Interface Builder source: {designable}"
nibs = sorted(p for p in app.rglob("*.nib") if not p.is_symlink())
wrapped = [str(p.relative_to(app)) for p in nibs if p.is_dir()]
assert not wrapped, f"Compiled nibs are not flattened: {wrapped}"
names = {p.name for p in nibs}
assert {"MainMenu.nib", "GraphDocument.nib", "StyleInspector.nib", "OAAboutPanel.nib", "OIScrollingTabbedInspector.nib"} <= names, sorted(names)

omnibase = app / "Contents/Frameworks/OmniBase.framework/OmniBase"
omnibase_data = omnibase.read_bytes()
omnibase_symbols = subprocess.run(["nm", "-a", str(omnibase)], capture_output=True, text=True, check=True).stdout
replacement = [needle.decode() for needle in NSERROR_REPLACEMENT_STRINGS if needle in omnibase_data or needle.decode() in omnibase_symbols]
assert not replacement, f"OmniBase still carries the NSError replacement (patch 0008): {replacement}"

report = {"app": str(app), "binaries": [str(p.relative_to(app)) for p in binaries], "private_classes": list(PRIVATE_CLASSES),
          "linkback": "no framework, no Info.plist key, no file naming it", "identity": identity, "privacy": declared, "nibs": [str(p.relative_to(app)) for p in nibs]}
(output / "app-bundle.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
print(f"PASS: {len(binaries)} Mach-O files bind none of {', '.join(PRIVATE_CLASSES)}; no LinkBack anywhere in the bundle; identity strings current (minimum macOS {target}); privacy manifest and export-compliance key present; {len(nibs)} flattened nibs, no designable.nib; no NSError replacement in OmniBase")
