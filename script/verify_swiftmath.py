#!/usr/bin/env python3
"""Check pinned native formula sources/resources without changing any files."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "Vendor" / "SwiftMath"


def verify(upstream=None):
    manifest = json.loads((VENDOR / "manifest.json").read_text())
    entries = manifest["files"]
    expected = {item["path"] for item in entries}
    actual = {
        str(path.relative_to(VENDOR))
        for path in VENDOR.rglob("*")
        if path.is_file() and path.name != "manifest.json"
        and ".build" not in path.parts and ".swiftpm" not in path.parts
    }
    if actual != expected:
        raise SystemExit(f"SwiftMath file set differs: missing={sorted(expected - actual)}, extra={sorted(actual - expected)}")
    if upstream:
        upstream = Path(upstream).resolve()
        revision = subprocess.check_output(["git", "-C", str(upstream), "rev-parse", "HEAD"], text=True).strip()
        if revision != manifest["revision"]:
            raise SystemExit(f"Expected upstream {manifest['revision']}; found {revision}")
    for item in entries:
        data = (VENDOR / item["path"]).read_bytes()
        if hashlib.sha256(data).hexdigest() != item["sha256"]:
            raise SystemExit("SwiftMath SHA256 mismatch: " + item["path"])
        if upstream and item["upstream_path"]:
            original = (upstream / item["upstream_path"]).read_bytes()
            if original != data:
                raise SystemExit("Vendored SwiftMath differs from upstream: " + item["path"])
    print(f"SwiftMath {manifest['version']}: verified {len(entries)} pinned source/resource files" +
          (" and byte-for-byte upstream comparison" if upstream else ""))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", type=Path, help="Optional checkout at the pinned upstream commit")
    verify(parser.parse_args().upstream)
