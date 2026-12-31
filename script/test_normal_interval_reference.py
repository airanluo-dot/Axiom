#!/usr/bin/env python3
"""Check finite normal intervals and endpoint errors through the actual CLI and MCP."""
from pathlib import Path

from test_normal_tail_reference import main
from version import ROOT


if __name__ == '__main__':
    raise SystemExit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/NormalIntervalAccuracy.json',
        default_output=ROOT / 'artifacts/normal-interval/ReferenceResults.json',
        checker=Path(__file__), suite='normal-interval', scope=__doc__))
