#!/usr/bin/env python3
"""Inspect the original layers and the icon actually built by Xcode."""
import json
from pathlib import Path
import xml.etree.ElementTree as ET

from distribution import checksum, regular, require
from version import ROOT

ICON = 'AppIcon'


def check_source():
    package = ROOT / 'Sources/AxiomApp' / (ICON + '.icon')
    data = json.loads(regular(package / 'icon.json').read_bytes())
    require(data['supported-platforms']['squares'] == 'shared', 'Missing Mac icon appearance')
    fills = {row.get('appearance', 'default') for row in data['fill-specializations']}
    require({'default', 'dark'} <= fills, 'Missing light or dark icon background')
    assets = package / 'Assets'
    layers = [layer['image-name'] for group in data['groups'] for layer in group['layers']]
    require(len(layers) == len(set(layers)) and len(layers) > 0 and set(layers) == {p.name for p in assets.iterdir()},
            'Missing, unused or duplicated icon artwork')
    result = {}
    for name in layers:
        file = regular(assets / name)
        svg = ET.parse(file).getroot()
        require(svg.get('viewBox') == '0 0 1024 1024' and len(svg) > 0, 'Incomplete icon layer')
        require(all(child.tag in {'{http://www.w3.org/2000/svg}path', '{http://www.w3.org/2000/svg}circle'}
                    for child in svg), 'The artwork must use local vector geometry')
        result[name] = checksum(file)
    project = (ROOT / 'Axiom.xcodeproj/project.pbxproj').read_text()
    require(project.count('ASSETCATALOG_COMPILER_APPICON_NAME = ' + ICON + ';') == 2,
            'Set the app icon for both Mac build configurations')
    return result


def check_installation(app: Path, info):
    resources = app / 'Contents/Resources'
    name = info.get('CFBundleIconName')
    file = info.get('CFBundleIconFile')
    require(name == ICON or file in (ICON, ICON + '.icns'), 'The installed app does not select its compiled icon')
    items = {}
    for resource in (resources / 'Assets.car', resources / (ICON + '.icns')):
        if resource.exists():
            require(regular(resource).stat().st_size > 0, 'Empty icon resource')
            items[resource.name] = checksum(resource)
    require(items, 'The icon source was not compiled into the app')
    return {'name': name, 'file': file, 'resources': items}


if __name__ == '__main__':
    print(json.dumps({'sourceLayers': check_source(), 'nativeCompilation': 'not-run-by-this-check'}))
