#!/usr/bin/env python3
"""Method replacement at launch must be safe for other threads (#31, OmniGroup patch 0008).

Omni's load actions replace system methods from +[OBObject initialize], while system frameworks
already run on other threads (in #31, AppIntents created an NSError on a utility queue and called the
half-installed NSError replacement, a NULL pointer). Compiles Checks/LaunchSwizzleChecks.m (it links
no Omni framework) and runs it against the given products' frameworks:

- launch, --runs fresh processes: threads create NSErrors and call +[NSBundle bundleForClass:],
  +[NSBundle bundleWithIdentifier:], -[NSConditionLock lockWhenCondition:beforeDate:] and -[NSColor set]
  from before the frameworks are dlopened until after the load actions ran. Every process must exit 0
  and record calls while +[OBObject initialize] installed the replacements (else it sampled nothing);
  afterwards NSError's initializer must come from Foundation (the replacement is gone) and the others
  from Omni (they were replaced while being called).
- control, one process: a fresh class per cycle is replaced with OmniBase's OBReplaceMethodImplementation
  while threads call it, storing the original from its return value (the old pattern) and with
  OBSetOriginalImplementation first. The first must see NULL originals (so the harness does reach the
  window; dozens per replacement on an Apple silicon Mac) and the second none.

What it proves: the NSError replacement is not installed, the remaining replacements installed while
other threads called them without a crash in these runs, and the stored-first pattern never exposes a
NULL original in the control, where the old pattern does. What it cannot prove: that no race is left. A pass is a sample of timings,
not every interleaving, and a run of the old code can pass too (a crash needs a thread to arrive inside
a window of microseconds). Checks/check-app-bundle.py checks statically that the NSError replacement's
strings stay out of OmniBase.

Windowless: no NSWindow, no NSApplication, no Graphink code; reads Debug or Release products.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog="Example: python3 Checks/check-launch-swizzles.py --products /private/tmp/own/Debug/Products/Debug --output /private/tmp/launch-swizzles-new")
parser.add_argument("--products", required=True, type=Path, help="Debug or Release products directory (contains Graphink.app and the frameworks)")
parser.add_argument("--output", required=True, type=Path, help="New evidence directory; existing paths are refused")
parser.add_argument("--runs", type=int, default=20, help="Fresh launch processes (default 20)")
parser.add_argument("--threads", type=int, default=8, help="Threads per process (default 8)")
parser.add_argument("--cycles", type=int, default=2000, help="Control replacements per pattern (default 2000)")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
products, output = args.products.resolve(), args.output.resolve()
if output.exists():
    parser.error("--output exists; choose a new directory")
frameworks = products / "Graphink.app/Contents/Frameworks"
if not (frameworks / "OmniBase.framework/OmniBase").is_file():
    parser.error("--products must contain Graphink.app with its embedded Omni frameworks")
if not (products / "OmniBase.framework/Headers/OBUtilities.h").is_file():
    parser.error("--products must contain OmniBase.framework with its headers")
assert __debug__, "Assertions must be enabled; do not use Python -O"
output.mkdir(parents=True)

source = root / "Checks/LaunchSwizzleChecks.m"
fixture = output / "launch-swizzle-checks"
command = ["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=26.0", "-fno-objc-arc", "-fblocks", "-DOMNI_BUILDING_FOR_MAC=1",
           "-Wall", "-Werror", "-F", str(products), "-framework", "Foundation", "-framework", "AppKit", str(source), "-o", str(fixture)]
(output / "compile-command.json").write_text(json.dumps(command, indent=2) + "\n")
compiled = subprocess.run(command, capture_output=True)
(output / "compile.log").write_bytes(compiled.stdout + compiled.stderr)
if compiled.returncode:
    raise SystemExit("FAIL compilation; inspect " + str(output / "compile.log"))
linked = subprocess.run(["otool", "-L", str(fixture)], capture_output=True, text=True, check=True).stdout
assert "Omni" not in linked, "The fixture must load the Omni frameworks itself, after its threads start"


def result_of(log):
    lines = [line for line in log.splitlines() if line.startswith("RESULT ")]
    return json.loads(lines[-1][len("RESULT "):]) if lines else None


receipt = {"products": str(products), "source_sha": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(),
           "fixture_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
           "frameworks": {name: hashlib.sha256((frameworks / f"{name}.framework/{name}").read_bytes()).hexdigest()
                          for name in ("OmniBase", "OmniFoundation", "OmniQuartz", "OmniAppKit")},
           "launch": [], "control": None}
failures = []
for run in range(args.runs):
    launched = subprocess.run([str(fixture), "launch", str(frameworks), str(args.threads)], capture_output=True, text=True, timeout=120)
    log = launched.stdout + launched.stderr
    (output / f"launch-{run:02d}.log").write_text(log)
    result = result_of(log)
    receipt["launch"].append({"run": run, "returncode": launched.returncode, "result": result})
    if launched.returncode != 0 or "PASS launch" not in log or "FAIL" in log:
        failures.append(f"launch run {run} exited {launched.returncode}; see launch-{run:02d}.log")
print(f"{'FAIL' if failures else 'PASS'} launch: {args.runs - len(failures)}/{args.runs} processes with {args.threads} threads each")
if receipt["launch"] and receipt["launch"][0]["result"]:
    for label, image in sorted(receipt["launch"][0]["result"]["implementations"].items()):
        print(f"  {label}: {image}")
    print("  calls while the frameworks loaded, per process: " + ", ".join(str((entry["result"] or {}).get("calls_while_loading")) for entry in receipt["launch"]))
    print("  calls while the load actions installed the replacements, per process: " + ", ".join(str((entry["result"] or {}).get("calls_while_installing")) for entry in receipt["launch"]))

control = subprocess.run([str(fixture), "control", str(frameworks), str(args.threads), str(args.cycles)], capture_output=True, text=True, timeout=600)
log = control.stdout + control.stderr
(output / "control.log").write_text(log)
receipt["control"] = {"returncode": control.returncode, "result": result_of(log)}
if control.returncode != 0 or "PASS control" not in log:
    failures.append("control: the old pattern exposed no NULL original, or the stored-first one did; see control.log")
counts = receipt["control"]["result"] or {}
print(f"{'PASS' if control.returncode == 0 else 'FAIL'} control over {args.cycles} replacements each: "
      f"original stored after install -> {counts.get('null_calls_original_stored_after')} NULL calls; "
      f"stored first -> {counts.get('null_calls_original_stored_first')}")
(output / "receipt.json").write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n")
if failures:
    raise SystemExit("FAIL launch swizzle checks:\n  " + "\n  ".join(failures) + f"\nEvidence: {output}")
print(f"PASS launch swizzle checks; evidence in {output}")
