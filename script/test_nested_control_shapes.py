#!/usr/bin/env python3
"""Check nested conditional plot paths using the existing exact line verifier."""
import sys

from test_conditional_component_shapes import main
from version import ROOT


if __name__ == '__main__':
    sys.exit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/NestedControlShapes.json',
        default_output=ROOT / 'artifacts/nested-control-shape/ReferenceResults.json'))
