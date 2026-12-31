#!/usr/bin/env python3
"""Read existing same-repository CI artifacts without running product tests."""
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
import zipfile

REPOSITORY = "airanluo-dot/Axiom"
RUN = 52928668157
ARTIFACTS = [18316020872]
OUTPUT = Path("artifacts/student-layout-evidence-readback")
TOKEN = os.environ["GITHUB_TOKEN"]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return None


def api(path):
    request = urllib.request.Request("https://api.github.com/repos/" + REPOSITORY + "/" + path,
        headers={"Authorization": "Bearer " + TOKEN, "Accept": "application/vnd.github+json",
                 "User-Agent": "Axiom-source-evidence-reader", "X-GitHub-Api-Version": "2022-11-28"})
    return json.loads(urllib.request.urlopen(request, timeout=60).read())


def archive_bytes(identifier):
    request = urllib.request.Request("https://api.github.com/repos/" + REPOSITORY
        + "/actions/artifacts/" + str(identifier) + "/zip",
        headers={"Authorization": "Bearer " + TOKEN, "User-Agent": "Axiom-source-evidence-reader"})
    try:
        response = urllib.request.build_opener(NoRedirect()).open(request, timeout=60)
        return response.read()
    except urllib.error.HTTPError as error:
        if error.code not in (301, 302, 303, 307, 308):
            raise
        location = error.headers["Location"]
        # Do not forward the repository token to the storage redirect.
        return urllib.request.urlopen(location, timeout=120).read()


def emit(label, value):
    print(label + " " + json.dumps(value, ensure_ascii=False), flush=True)


def selected(name):
    name = name.removeprefix("artifacts/")
    if ".xcresult/" in name:
        return False
    if "/Attachments/" in name:
        return name.endswith("manifest.json")
    if name.endswith(".png"):
        return Path(name).name in ("01-entered-curves-and-intersections.png", "02-canvas-before-save.png",
                                   "05-reopened-curves-and-intersections.png", "06-canvas-after-reopen.png")
    if name.startswith(("native-student-ui/", "native-ui-build/", "native-ui-bundle/",
                        "native-crashes/", "ui-evidence-controls/", "native-source/")):
        return name.endswith((".json", ".xml", ".txt", ".log", ".stdout", ".stderr", ".png", ".axiom"))
    return name.endswith((".json", ".xml")) and "/" not in name


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    run = api("actions/runs/" + str(RUN))
    if run.get("head_sha") != "cea46e9ae39b9e5369bbc7612ece83d8583f817b":
        raise RuntimeError("Source run head differs from the reviewed native editor commit")
    if run["status"] != "completed":
        raise RuntimeError("The source run has not completed")
    index = {"schemaVersion": 1, "sourceRun": RUN, "sourceRunConclusion": run["conclusion"],
             "sourceRunHead": run["head_sha"], "readerSucceeded": False,
             "scope": "Artifact identity, recorded receipts and diagnostics only. This job does not run or pass product tests.",
             "artifacts": []}
    for identifier in ARTIFACTS:
        metadata = api("actions/artifacts/" + str(identifier))
        if metadata.get("expired"):
            raise RuntimeError("Source artifact expired; rerun source verification")
        if metadata.get("workflow_run", {}).get("id") != RUN:
            raise RuntimeError("Artifact belongs to a different source run")
        raw = archive_bytes(identifier)
        if len(raw) != 1578564 or hashlib.sha256(raw).hexdigest() != "f9c609881fafc2690f485e768e3f891d3e72012cadcf876c4acd1ecf394e4080":
            raise RuntimeError("Original layout archive differs from the reviewed published identity")
        if len(raw) != metadata["size_in_bytes"]:
            raise RuntimeError("Downloaded artifact byte count disagrees with source metadata")
        if len(raw) > 128 * 1024 * 1024:
            raise RuntimeError("Artifact exceeds the reader's bounded memory budget")
        checksum = hashlib.sha256(raw).hexdigest()
        if metadata.get("digest") != "sha256:" + checksum:
            raise RuntimeError("Downloaded artifact bytes disagree with published SHA256")
        (OUTPUT / (str(identifier) + ".zip")).write_bytes(raw)
        record = {"id": identifier, "name": metadata["name"], "bytes": len(raw),
                  "SHA256": checksum, "publishedDigest": metadata["digest"],
                  "entries": [], "selected": []}
        emit("AXIOM_ARCHIVE_IDENTITY", {k: v for k, v in record.items() if k not in ("entries", "selected")})
        if len(raw) <= 2 * 1024 * 1024:
            emit("AXIOM_ORIGINAL_ARCHIVE", {"artifact": identifier, "bytes": len(raw),
                "SHA256": checksum, "base64": base64.b64encode(raw).decode("ascii")})
        with zipfile.ZipFile(io.BytesIO(raw)) as archive:
            for info in archive.infolist():
                record["entries"].append({"path": info.filename, "bytes": info.file_size, "CRC": info.CRC})
                if info.is_dir() or not selected(info.filename):
                    continue
                if info.file_size > 8 * 1024 * 1024:
                    record["selected"].append({"path": info.filename, "notRead": "file exceeds the 8 MiB selected-text budget"})
                    continue
                data = archive.read(info)
                item = {"artifact": identifier, "path": info.filename, "bytes": len(data),
                        "SHA256": hashlib.sha256(data).hexdigest()}
                # Store only selected text, never unpack an arbitrary archive path.
                destination = OUTPUT / str(identifier) / ("selected-" + str(len(record["selected"])) + "-" + Path(info.filename).name)
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(data)
                item["savedPath"] = str(destination)
                record["selected"].append(item)
                if info.filename.endswith(".png"):
                    emit("AXIOM_PNG", {**item, "base64": base64.b64encode(data).decode("ascii")})
                    continue
                text = data.decode("utf-8", errors="replace")
                if info.filename.endswith((".json", ".axiom")):
                    try:
                        value = json.loads(text)
                        if len(data) > 256 * 1024:
                            summary = {key: entry for key, entry in value.items()
                                       if isinstance(entry, (str, int, float, bool, type(None)))}
                            shapes = {key: {"type": type(entry).__name__, "count": len(entry)}
                                      for key, entry in value.items() if isinstance(entry, (list, dict))}
                            emit("AXIOM_RECEIPT_SUMMARY", {**item, "value": summary, "collections": shapes})
                        else:
                            emit("AXIOM_RECEIPT", {**item, "value": value})
                    except ValueError:
                        emit("AXIOM_TEXT", {**item, "text": text[-240000:], "printedTailOnly": len(text) > 240000})
                elif info.filename.endswith(".xml"):
                    try:
                        root = ET.fromstring(data)
                        cases = list(root.iter("testcase"))
                        emit("AXIOM_XUNIT", {**item, "root": root.tag, "attributes": root.attrib,
                            "caseCount": len(cases),
                            "failures": [{"attributes": c.attrib, "messages": [ET.tostring(e, encoding="unicode") for e in c
                                         if e.tag in ("failure", "error")]}
                                         for c in cases if any(e.tag in ("failure", "error") for e in c)],
                            "skipped": sum(any(e.tag == "skipped" for e in c) for c in cases)})
                    except ET.ParseError:
                        emit("AXIOM_TEXT", {**item, "text": text[-240000:], "printedTailOnly": len(text) > 240000})
                elif (any(word in Path(info.filename).name for word in ("test-without", "xcresult", "raster", "result", "launch"))
                      or ("/Attachments/" in info.filename and info.filename.endswith(".txt"))
                      or Path(info.filename).name in ("SourceFingerprint.txt", "WorktreeStatus.txt")):
                    emit("AXIOM_TEXT", {**item, "text": text[-240000:], "printedTailOnly": len(text) > 240000})
        index["artifacts"].append(record)
    index["readerSucceeded"] = True
    (OUTPUT / "Readback.json").write_text(json.dumps(index, ensure_ascii=False, indent=2) + "\n")
    emit("AXIOM_READBACK_INDEX", index)


if __name__ == "__main__":
    main()
