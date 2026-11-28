#!/usr/bin/env python3
"""Every target of a plain Xcode build requires macOS 26.0.

Runs `xcodebuild -project P -alltargets -showBuildSettings -json` for each project the workspace
builds, Debug and Release, with no build-setting overrides (what Xcode itself and
.github/scripts/build.sh use), and requires
MACOSX_DEPLOYMENT_TARGET = 26.0 for every macOS target: the app, the graphink helper, the model, the Omni
frameworks and FixStringsFile (Omni's -server and non-macOS variants are listed, not checked). The value comes from OmniGroup patch 0006. Needs Xcode and the bootstrapped
OmniGroup; builds nothing.
"""
import json
from pathlib import Path
import re
import subprocess

TARGET = "26.0"
REQUIRED = {"Graphink", "graphink", "GraphSketcherModel", "OmniAppKit", "OmniBase", "OmniFoundation",
            "OmniInspector", "OmniQuartz", "OmniUnzip"}
root = Path(__file__).resolve().parent.parent
assert __debug__, "Assertions must be enabled; do not use Python -O"

# The projects that build what Graphink.app ships, plus the FixStringsFile build tool: the workspace's
# own projects (minus the container that only holds the ALL aggregate) and the two it nests.
workspace = (root / "GraphSketcher-Mac.xcworkspace/contents.xcworkspacedata").read_text()
projects = [m for m in re.findall(r'location = "group:([^"]+\.xcodeproj)"', workspace) if m != "GraphSketcher/GraphSketcher.xcodeproj"]
projects += ["GraphSketcher/App/GraphSketcher.xcodeproj", "GraphSketcher/Model/GraphSketcherModel.xcodeproj"]

for configuration in ("Debug", "Release"):
    targets, aggregates, other = {}, [], []
    for project in projects:
        command = ["xcodebuild", "-project", project, "-alltargets", "-configuration", configuration, "-showBuildSettings", "-json"]
        result = subprocess.run(command, cwd=root, capture_output=True, text=True)
        assert result.returncode == 0, f"{project}: {result.stderr[-2000:]}"
        for entry in json.loads(result.stdout):
            settings = entry["buildSettings"]
            if not settings.get("PRODUCT_TYPE"):  # an aggregate builds nothing and has no deployment target of its own
                aggregates.append(entry["target"])
                continue
            # Omni's -server (Target-Server-Common) and watchOS/iOS variants are never built for Graphink.
            if entry["target"].endswith("-server") or settings.get("PLATFORM_NAME") != "macosx":
                other.append(entry["target"])
                continue
            targets[f'{project}:{entry["target"]}'] = settings
    products = {settings.get("PRODUCT_NAME") for settings in targets.values()}
    assert REQUIRED <= products, f"{configuration}: missing {sorted(REQUIRED - products)} in {sorted(products)}"
    wrong = {name: settings.get("MACOSX_DEPLOYMENT_TARGET") for name, settings in targets.items()
             if settings.get("MACOSX_DEPLOYMENT_TARGET") != TARGET}
    assert not wrong, f"{configuration}: targets not at macOS {TARGET}: {wrong}"
    names = sorted({name.split(":")[1] for name in targets})
    print(f"PASS {configuration}: {len(targets)} targets in {len(projects)} projects at MACOSX_DEPLOYMENT_TARGET = {TARGET} "
          f"({', '.join(names)}); skipped: aggregates {', '.join(sorted(set(aggregates))) or 'none'}; not built for Graphink {', '.join(sorted(set(other))) or 'none'}")
