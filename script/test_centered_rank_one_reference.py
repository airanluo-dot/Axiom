#!/usr/bin/env python3
"""Verify centered rank-one conics, closed arcs and direct conic results in CLI and MCP."""
from test_conic_precision_reference import main
from version import ROOT


if __name__ == '__main__':
    raise SystemExit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/CenteredRankOne.json',
        default_output=ROOT / 'artifacts/centered-rank-one/ReferenceResults.json'))
