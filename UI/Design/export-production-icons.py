#!/usr/bin/env python3
"""Export the owned SVG masters into the app's icon asset catalog."""
import argparse
import json
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
DEFAULT = HERE.parent.parent / 'GraphSketcher/App/Images/Icons.xcassets'


def image_set(name, template):
    """Contents.json of one imageset: a single vector PDF, sized by its own page box."""
    return {
        'images': [{'filename': f'{name}.pdf', 'idiom': 'universal'}],
        'info': {'author': 'xcode', 'version': 1},
        'properties': {'preserves-vector-representation': True,
                       'template-rendering-intent': 'template' if template else 'original'},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        epilog='Example: python3 UI/Design/export-production-icons.py --output /private/tmp/gs-icons-review.xcassets')
    parser.add_argument('--output', type=Path, default=DEFAULT,
                        help='Asset catalog to write; regenerates only the named imagesets (default: app Images/Icons.xcassets).')
    args = parser.parse_args()
    meanings = json.loads((HERE / 'Production/meanings.json').read_text())
    for name, item in meanings.items():
        assert name and '/' not in name and '\\' not in name
        assert item['source'] == f'gs-{name}.svg'
        assert item['width'] > 0 and item['height'] > 0 and type(item['template']) is bool
        root = ET.parse(HERE / 'Production' / item['source']).getroot()
        assert root.get('viewBox') == f'0 0 {item["width"]:g} {item["height"]:g}'
    assert len(meanings) == 54
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / 'Contents.json').write_text(json.dumps({'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')
    for name, item in meanings.items():
        folder = args.output / f'{name}.imageset'
        folder.mkdir(exist_ok=True)
        # The PDF page box (width x height points at 72 dpi) is the size AppKit gives the image.
        subprocess.run(['rsvg-convert', '--format', 'pdf', '--dpi-x', '72', '--dpi-y', '72',
                        '--output', str(folder / f'{name}.pdf'),
                        str(HERE / 'Production' / item['source'])], check=True)
        (folder / 'Contents.json').write_text(json.dumps(image_set(name, item['template']), indent=2) + '\n')
    print(f'Exported {len(meanings)} imagesets to {args.output}')


if __name__ == '__main__':
    main()
