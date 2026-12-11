#!/usr/bin/env python3
"""Assert the icon asset catalog: the 54 names, original point sizes, template intent and PDFs."""
from pathlib import Path
import hashlib
import json
import re
import subprocess
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
CATALOG = ROOT / 'GraphSketcher/App/Images/Icons.xcassets'
KEPT = {'GraphSketcher/App/Images/experimental.png'}


def expected_images():
    assets = json.loads((HERE / 'asset-inventory.json').read_text())['assets']
    expected = {}
    for asset in assets:
        if asset['scale'] != 1:
            continue
        family, name = asset['family'], asset['name']
        if family == 'Toolbar':
            size = [24, 24]
        elif family == 'Inspectors' and asset['callers']:
            size = asset.get('pdf_page_points', asset.get('frames', [{}])[0].get('pixels'))
        elif name == 'errorbar-for-sheet':
            size = asset['pdf_page_points']
        else:
            continue
        expected[name] = size
    assert len(expected) == 54, len(expected)
    return expected


def main():
    expected = expected_images()
    meanings = json.loads((HERE / 'Production/meanings.json').read_text())
    assert set(meanings) == set(expected)
    assert {p.name for p in CATALOG.iterdir()} == {'Contents.json'} | {f'{n}.imageset' for n in expected}
    for name, size in expected.items():
        item = meanings[name]
        assert [item['width'], item['height']] == size, (name, item)
        assert type(item['template']) is bool
        assert item['meaning'] and item['source'] == f'gs-{name}.svg'
        svg = ET.parse(HERE / 'Production' / item['source']).getroot()
        assert svg.get('viewBox') == f'0 0 {size[0]:g} {size[1]:g}'
        assert all(e.tag.split('}')[-1] in ('svg', 'title', 'desc', 'g', 'path', 'circle', 'rect', 'line', 'ellipse') for e in svg.iter())
        folder = CATALOG / f'{name}.imageset'
        assert {p.name for p in folder.iterdir()} == {'Contents.json', f'{name}.pdf'}, name
        contents = json.loads((folder / 'Contents.json').read_text())
        assert contents['images'] == [{'filename': f'{name}.pdf', 'idiom': 'universal'}], name
        assert contents['properties'] == {'preserves-vector-representation': True,
            'template-rendering-intent': 'template' if item['template'] else 'original'}, name
        pdf = folder / f'{name}.pdf'
        info = subprocess.check_output(['pdfinfo', str(pdf)], text=True)
        assert re.search(r'Pages:\s+1\b', info), name
        page = re.search(r'Page size:\s*([\d.]+) x ([\d.]+) pts', info)
        # The page box is the point size AppKit gives the catalog image.
        assert [float(v) for v in page.groups()] == size, (name, page.groups())
        assert len(subprocess.check_output(['pdfimages', '-list', str(pdf)], text=True).strip().splitlines()) == 2, name
    # The inventory is the 2026-11-12 baseline of the original images. Only experimental.png
    # still ships; every replaced or unused original is gone, so none of it can load.
    kept = 0
    for asset in json.loads((HERE / 'asset-inventory.json').read_text())['assets']:
        path = ROOT / asset['path']
        if asset['path'] in KEPT:
            assert hashlib.sha256(path.read_bytes()).hexdigest() == asset['sha256'], asset['path']
            kept += 1
        else:
            assert not path.exists(), f'{asset["path"]} was removed with the legacy images'
    assert kept == len(KEPT)
    print(f'PASS: {len(expected)} imagesets with template intent, SVG masters, vector PDF sizes; '
          f'{kept} original kept unchanged, every other original removed')


if __name__ == '__main__':
    main()
