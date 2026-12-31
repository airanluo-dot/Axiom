#!/usr/bin/env python3
"""Verify and stage the archived native pen samples; never render or infer in Python."""
import argparse
import hashlib
import json
from pathlib import Path

STROKES_SHA256 = "1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf"


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path(__file__).resolve().parents[1] / "Docs/ValidationCases/HandwritingFraction.strokes.json")
    parser.add_argument("--output", type=Path, required=True, help="Existing six-image fixture directory; only the separate stroke JSON is added.")
    args = parser.parse_args()
    source = args.source.resolve(strict=True)
    raw = source.read_bytes()
    if len(raw) != 2885 or digest(raw) != STROKES_SHA256:
        raise SystemExit("Original stroke fixture SHA256 mismatch")
    drawing = json.loads(raw)
    args.output.mkdir(parents=True, exist_ok=True)
    destination = args.output / "handwriting-fraction.strokes.json"
    if destination.exists() and destination.read_bytes() != raw:
        raise SystemExit(f"Refusing to replace a different fixture: {destination}")
    if not destination.exists():
        destination.write_bytes(raw)
    receipt = {
        "source": str(source),
        "provenance": "Docs/ValidationCases/HandwritingFraction.provenance.json identifies the original Build48 native archive.",
        "output": str(destination.resolve()), "source_sha256": digest(raw), "source_bytes": len(raw),
        "stroke_ids": [stroke["id"] for stroke in drawing["strokes"]],
        "stroke_count": len(drawing["strokes"]),
        "point_count": sum(len(stroke["points"]) for stroke in drawing["strokes"]),
        "native_rasterization_executed": False, "native_inference_executed": False,
        "scope": "Only the exact archived JSON bytes were copied from the tracked fixture. The existing six images are unchanged. PNG generation and formula prediction must execute natively on macOS."
    }
    (args.output / "handwriting-source-preparation.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
