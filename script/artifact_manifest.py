#!/usr/bin/env python3
"""Describe actual artifacts; do not infer notarization or manual acceptance."""
import hashlib
import json
import os
import pathlib
import subprocess
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version

v = version()
files = []
for path in sorted((ROOT / "dist").glob("Axiom-*")):
    if path.is_file() and path.suffix in (".dmg", ".zip"):
        files.append({"name": path.name, "bytes": path.stat().st_size, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
data = {
    "release": v["semver"], "build": v["build"],
    "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
    "sdk": subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-version"], text=True).strip(),
    "signature": "developer-id" if os.environ.get("AXIOM_SIGNING_IDENTITY", "-") != "-" else "ad-hoc",
    "notarized": bool(os.environ.get("AXIOM_NOTARY_PROFILE")),
    "physicalMacAcceptance": "not-established-by-this-script", "files": files
}
(ROOT / "dist/BuildManifest.json").write_text(json.dumps(data, indent=2) + "\n")

