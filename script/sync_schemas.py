#!/usr/bin/env python3
"""Mirror canonical open schemas into the offline Swift package resource bundle."""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NAMES = ("workspace", "geometry", "strokes", "function-plugin", "plot-series")

def synchronize(check=False):
    destination = ROOT / "Sources/AxiomDocument/Resources"
    if not check:
        destination.mkdir(parents=True, exist_ok=True)
    for name in NAMES:
        source = ROOT / "Schema" / (name + ".schema.json")
        target = destination / source.name
        if check:
            if not target.is_file() or target.read_bytes() != source.read_bytes():
                raise SystemExit("Bundled schema is out of date; run python3 script/sync_schemas.py: " + name)
        else:
            target.write_bytes(source.read_bytes())

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    synchronize(parser.parse_args().check)
