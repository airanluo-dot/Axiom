#!/usr/bin/env python3
"""Check fixed resultant-factor/Sturm conic cases through actual CLI and MCP."""
import sys

from test_conic_precision_reference import main
from version import ROOT


if __name__ == '__main__':
    sys.exit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/FactoredConicIntersections.json',
        default_output=ROOT / 'artifacts/factored-conic-intersections/ReferenceResults.json'))
