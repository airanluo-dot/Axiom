#!/usr/bin/env python3
"""Check fixed planar constructions, typed transformations and exact incidence through CLI and MCP."""
import json
from pathlib import Path
from test_arc_intersections_reference import check
from test_native_polynomial_solve_reference import main
from version import ROOT


FIXTURE = ROOT / 'Docs/ValidationCases/PlanarGeometry.json'


if __name__ == '__main__':
    references = json.loads(FIXTURE.read_text())['cases']
    if not all(c['expected'].get('coverageIDs') and c['expected'].get('basis') for c in references):
        raise ValueError('A planar case lacks its requirement or mathematical basis')
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
        default_output=ROOT / 'artifacts/planar-geometry/ReferenceResults.json'))
