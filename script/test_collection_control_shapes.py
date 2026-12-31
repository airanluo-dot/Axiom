#!/usr/bin/env python3
"""Check structural collection operations inside conditional graph families."""
import sys
from test_conditional_component_shapes import main
from version import ROOT

if __name__ == '__main__':
    sys.exit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/CollectionControlShapes.json',
        default_output=ROOT / 'artifacts/collection-control-shape/ReferenceResults.json'))
