#!/usr/bin/env python3
"""Finite binary64 ray gliders and existing typed angle controls through actual CLI/MCP."""
from pathlib import Path

from test_arc_intersections_reference import check
from test_native_polynomial_solve_reference import main
from version import ROOT

if __name__ == '__main__':
    raise SystemExit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/GeometryMeasurementRange.json',
        default_output=ROOT / 'artifacts/geometry-measurement/ReferenceResults.json',
        check_case=check, entry_point=Path(__file__), scope=__doc__))
