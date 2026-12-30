#!/usr/bin/env python3
"""Check pinned native formula sources/resources without changing any files."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "Vendor" / "SwiftMath"


def verify(upstream=None):
    manifest = json.loads((VENDOR / "manifest.json").read_text())
    entries = manifest["files"]
    expected = {item["path"] for item in entries}
    if len(expected) != len(entries):
        raise SystemExit("SwiftMath manifest contains duplicate paths")
    by_path = {item["path"]: item for item in entries}
    patches = manifest.get("patches", [])
    patch_by_id = {patch["id"]: patch for patch in patches}
    if len(patch_by_id) != len(patches):
        raise SystemExit("SwiftMath manifest contains duplicate patch IDs")
    for path in expected:
        if Path(path).is_absolute() or ".." in Path(path).parts:
            raise SystemExit("SwiftMath manifest contains a non-local path: " + path)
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
        # For upstream files, sha256 always describes the original bytes.
        # A controlled local modification has a separate hash and patch ID.
        actual_hash = item.get("patched_sha256", item["sha256"])
        if hashlib.sha256(data).hexdigest() != actual_hash:
            raise SystemExit("SwiftMath SHA256 mismatch: " + item["path"])
        patch_id = item.get("patch_id")
        if patch_id and (patch_id not in patch_by_id or item["path"] not in patch_by_id[patch_id]["files"]):
            raise SystemExit("SwiftMath file has an unregistered patch: " + item["path"])
        if "patched_sha256" in item and (not patch_id or not item["upstream_path"]):
            raise SystemExit("SwiftMath patched file lost upstream provenance: " + item["path"])

    patched_paths = set()
    for patch in patches:
        if patch["path"] not in expected or by_path[patch["path"]].get("patch_id"):
            raise SystemExit("SwiftMath patch file is not independently locked: " + patch["path"])
        for path in patch["files"]:
            if path in patched_paths or path not in by_path or by_path[path].get("patch_id") != patch["id"]:
                raise SystemExit("SwiftMath patch file set is inconsistent: " + path)
            patched_paths.add(path)

    # Verify the patch reverses to the exact original bytes, even offline. This
    # writes only to a disposable directory, never to Vendor or an upstream tree.
    with tempfile.TemporaryDirectory(prefix="axiom-swiftmath-verify-") as scratch:
        scratch = Path(scratch)
        for path in patched_paths:
            target = scratch / path
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(VENDOR / path, target)
        for patch in reversed(patches):
            result = subprocess.run(["git", "apply", "--reverse", "--unidiff-zero", "--whitespace=nowarn",
                                     str(VENDOR / patch["path"])], cwd=scratch,
                                    capture_output=True, text=True)
            if result.returncode:
                raise SystemExit("SwiftMath patch does not reverse cleanly: " + patch["id"] + "\n" + result.stderr)
        restored = {str(path.relative_to(scratch)) for path in scratch.rglob("*") if path.is_file()}
        expected_restored = {path for path in patched_paths if by_path[path]["upstream_path"]}
        if restored != expected_restored:
            raise SystemExit("SwiftMath patch restoration file set differs")
        for item in entries:
            if not item["upstream_path"]:
                continue
            original = ((scratch if item["path"] in patched_paths else VENDOR) / item["path"]).read_bytes()
            if hashlib.sha256(original).hexdigest() != item["sha256"]:
                raise SystemExit("SwiftMath original SHA256 mismatch: " + item["path"])
            git_blob = hashlib.sha1(b"blob " + str(len(original)).encode() + b"\0" + original).hexdigest()
            if git_blob != item["upstream_git_blob"]:
                raise SystemExit("SwiftMath original Git blob mismatch: " + item["path"])
            if upstream and (upstream / item["upstream_path"]).read_bytes() != original:
                raise SystemExit("SwiftMath original differs from pinned upstream: " + item["path"])
    print(f"SwiftMath {manifest['version']}: verified {len(entries)} pinned source/resource files" +
          f", {len(patches)} reversible local patches and original source hashes" +
          ("; byte-for-byte upstream comparison passed" if upstream else ""))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", type=Path, help="Optional checkout at the pinned upstream commit")
    verify(parser.parse_args().upstream)
