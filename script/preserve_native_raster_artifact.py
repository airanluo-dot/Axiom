#!/usr/bin/env python3
"""Preserve the completed native raster artifact; do not run product code."""
import base64
import hashlib
import json
import os
from pathlib import Path
import urllib.error
import urllib.request

REPOSITORY = "airanluo-dot/Axiom"
RUN = 52917415544
ARTIFACT = 18309832266
EXPECTED_SHA256 = "2a8abd186672ded8875e8623d70d9debe9d4a7b8dd5b3b540639a068ffe231b2"
TOKEN = os.environ["GITHUB_TOKEN"]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return None


def request(path):
    return urllib.request.Request("https://api.github.com/repos/" + REPOSITORY + "/" + path,
        headers={"Authorization": "Bearer " + TOKEN, "Accept": "application/vnd.github+json",
                 "User-Agent": "Axiom-native-raster-evidence", "X-GitHub-Api-Version": "2022-11-28"})


def main():
    run = json.loads(urllib.request.urlopen(request("actions/runs/" + str(RUN)), timeout=60).read())
    metadata = json.loads(urllib.request.urlopen(request("actions/artifacts/" + str(ARTIFACT)), timeout=60).read())
    if run["status"] != "completed" or run["conclusion"] != "success":
        raise RuntimeError("The original native run did not complete successfully")
    if metadata.get("expired") or metadata.get("workflow_run", {}).get("id") != RUN:
        raise RuntimeError("Wrong or expired original native artifact")
    try:
        raw = urllib.request.build_opener(NoRedirect()).open(request("actions/artifacts/" + str(ARTIFACT) + "/zip"), timeout=60).read()
    except urllib.error.HTTPError as error:
        if error.code not in (301, 302, 303, 307, 308):
            raise
        # Storage receives only its signed URL, never the repository token.
        raw = urllib.request.urlopen(error.headers["Location"], timeout=120).read()
    checksum = hashlib.sha256(raw).hexdigest()
    if len(raw) != 33651 or checksum != EXPECTED_SHA256 or metadata.get("digest") != "sha256:" + checksum:
        raise RuntimeError("Original native archive bytes changed")
    output = Path("artifacts/matrix-boundary/NativeRaster-bb3dc585.zip")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(raw)
    print("AXIOM_NATIVE_RASTER_ARCHIVE " + json.dumps({
        "sourceRun": RUN, "sourceCommit": run["head_sha"], "artifact": ARTIFACT,
        "bytes": len(raw), "sha256": checksum, "base64": base64.b64encode(raw).decode("ascii"),
        "scope": "Byte-preserved existing native evidence. No new product execution."
    }), flush=True)


if __name__ == "__main__":
    main()
