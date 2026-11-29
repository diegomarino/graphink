#!/usr/bin/env python3
"""Automatic tick spacing (#57): axes that grow or shrink to new data never pick too many ticks.

Compiles Checks/AxisTickChecks.m against Debug products of this checkout (model framework only, in an
isolated fixture bundle with a unique preference domain) and runs it windowless: pastes through the
production importer and the scaling Edit > Paste does after it (12..1234 at three canvas sizes, linear
and log), fits from ranges orders of magnitude wider or narrower, user spacing, and single points.
Fails if the model logs any assertion for a case, if an axis spans more than RSMaximumNumberOfTicks
(200) ticks, or if the automatic spacing for a range depends on the range the axis had before.
Writes the rows to OUTPUT/axis-ticks.tsv. No app is launched.
"""
import argparse
import json
import plistlib
import re
import subprocess
import uuid
from pathlib import Path

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__, epilog='Example: python3 Checks/check-axis-ticks.py --products /private/tmp/GraphSketcher-build.X/Debug/Products/Debug --output /private/tmp/gs-axis-ticks-new')
parser.add_argument('--products', required=True, type=Path, help='Absolute Debug products directory built from this checkout')
parser.add_argument('--output', required=True, type=Path, help='New evidence directory; existing paths refused')
args = parser.parse_args()
products, output = args.products.resolve(), args.output.resolve()
if not args.products.is_absolute() or not (products / 'GraphSketcherModel.framework/GraphSketcherModel').exists():
    parser.error('--products must be an absolute products directory containing GraphSketcherModel.framework')
if output.exists():
    parser.error('--output already exists')
assert __debug__, 'Assertions must be enabled; do not use Python -O'

bundle = output / 'AxisTickChecks.app/Contents'
(bundle / 'MacOS').mkdir(parents=True)
info = plistlib.loads((root / 'GraphSketcher/App/Info.plist').read_bytes())
# Fixtures never declare document types, UTIs, URL schemes or services (Checks/check-fixture-bundles.py).
for key in ('NSMainNibFile', 'CFBundleDocumentTypes', 'UTExportedTypeDeclarations', 'UTImportedTypeDeclarations', 'CFBundleURLTypes', 'NSServices'):
    info.pop(key, None)
info.update(CFBundleExecutable='checks', CFBundleIdentifier='com.graphsketcher.axistickchecks.' + uuid.uuid4().hex,
            CFBundleVersion='1', CFBundleShortVersionString='1.0', OFControllerClass='OFController',
            LSMinimumSystemVersion='26.0', NSHumanReadableCopyright='Copyright 2026 axis tick regression fixture')
(bundle / 'Info.plist').write_bytes(plistlib.dumps(info))
probe = bundle / 'MacOS/checks'
command = ['xcrun', 'clang', '-fno-objc-arc', '-fblocks', '-Wall', '-Werror', '-Wno-deprecated-declarations', '-DOMNI_BUILDING_FOR_MAC=1',
           '-include', 'Cocoa/Cocoa.h', '-include', str(root / 'GraphSketcher/Model/GraphSketcherModel_Prefix.h'),
           '-F', str(products), '-framework', 'Cocoa', '-framework', 'GraphSketcherModel',
           '-framework', 'OmniBase', '-framework', 'OmniFoundation', '-framework', 'OmniAppKit',
           '-Wl,-rpath,' + str(products), str(root / 'Checks/AxisTickChecks.m'), '-o', str(probe)]
result = subprocess.run(command, capture_output=True)
(output / 'compile.log').write_bytes(result.stdout + result.stderr)
if result.returncode:
    raise SystemExit('Compilation failed; inspect ' + str(output / 'compile.log'))

result = subprocess.run([str(probe)], capture_output=True)
stdout, stderr = result.stdout.decode(errors='replace'), result.stderr.decode(errors='replace')
(output / 'stdout.log').write_text(stdout)
(output / 'stderr.log').write_text(stderr)

# Tie every assertion the model logs to the case that was running.
assertions, case = {}, None
for line in stderr.splitlines():
    marker = re.fullmatch(r'CASE (\S+)', line)
    if marker:
        case = marker.group(1)
    elif re.search(r'\b(ASSERT|NOTREACHED|PRECONDITION|OBASSERT_NULL)\w* failed', line) or 'Exception raised' in line:
        assertions.setdefault(case or '(before the first case)', []).append(line)

rows = [line.split('\t')[1:] for line in stdout.splitlines() if line.startswith('ROW\t')]
spacings = [line.split('\t')[1:] for line in stdout.splitlines() if line.startswith('SPACING\t')]
with (output / 'axis-ticks.tsv').open('w') as table:
    table.write('case\thow\ttype\tfrom\tdata\tcanvas\tmin\tmax\tspacing\tticks\tresult\tassertions\n')
    for row in rows:
        table.write('\t'.join(row + [str(len(assertions.get(row[0], [])))]) + '\n')
    table.write('\ncase\taxis was\tasked for\tspacing\tspacing on a fresh axis\tresult\tassertions\n')
    for row in spacings:
        table.write('\t'.join(row + [str(len(assertions.get(row[0], [])))]) + '\n')
print((output / 'axis-ticks.tsv').read_text())
for name, lines in assertions.items():
    print(f'ASSERTIONS in {name}:', *lines, sep='\n  ')

passed = (result.returncode == 0 and not assertions and 'COMPLETE axis tick checks' in stdout and len(rows) == 27
          and len(spacings) == 4 and all(row[10] == 'ok' for row in rows) and all(row[5] == 'ok' for row in spacings))
(output / 'verification.json').write_text(json.dumps({'passed': passed, 'nativeLaunch': False, 'products': str(products),
    'cases': len(rows) + len(spacings), 'casesWithAssertions': sorted(assertions)}, indent=2) + '\n')
print('PASS axis ticks' if passed else 'FAIL axis ticks')
raise SystemExit(0 if passed else 1)
