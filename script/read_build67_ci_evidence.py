#!/usr/bin/env python3
"""Transport original Build 67 evidence only; never build or execute Axiom."""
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

ROOT = Path(__file__).resolve().parents[1]
PLAN_PATH = ROOT / "Docs/Evidence/Build67-167527a/ReaderPlan.json"
OUTPUT = ROOT / "artifacts/build67-original-readback"
REPOSITORY = "airanluo-dot/Axiom"
TOKEN = os.environ["GITHUB_TOKEN"]
MAX_ARCHIVE = 128 * 1024 * 1024
MAX_SELECTED = 16 * 1024 * 1024
RAW_CHUNK = 24 * 1024

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        return None

def request(path, binary=False):
    original = urllib.request.Request(
        "https://api.github.com/repos/" + REPOSITORY + "/" + path,
        headers={"Authorization": "Bearer " + TOKEN,
                 "Accept": "application/vnd.github+json",
                 "User-Agent": "Axiom-original-evidence-reader",
                 "X-GitHub-Api-Version": "2022-11-28"})
    try:
        with urllib.request.build_opener(NoRedirect()).open(original, timeout=45) as response:
            data = response.read(MAX_ARCHIVE + 1)
    except urllib.error.HTTPError as error:
        if error.code not in (301, 302, 303, 307, 308):
            raise
        location = error.headers["Location"]
        # The storage redirect receives no GitHub authorization header.
        try:
            with urllib.request.urlopen(location, timeout=90) as response:
                data = response.read(MAX_ARCHIVE + 1)
        except (urllib.error.HTTPError, urllib.error.URLError) as transfer_error:
            # Do not print the signed redirect URL in a traceback.
            raise RuntimeError("Original GitHub storage transfer failed") from None
    if len(data) > MAX_ARCHIVE:
        raise ValueError("Response exceeds the explicit evidence byte limit")
    return data if binary else json.loads(data)

def emit(label, value):
    print(label + " " + json.dumps(value, ensure_ascii=False), flush=True)

def checksum(data):
    return hashlib.sha256(data).hexdigest()

def canonical(name):
    return name.removeprefix("artifacts/")

def selected(name):
    name = canonical(name)
    if ".xcresult/" in name:
        return False
    if "/Attachments/" in name or name.startswith("Attachments/"):
        return name.endswith((".ips", ".crash")) or Path(name).name == "manifest.json"
    if name.endswith(".xml") or name == "NativeResults.json":
        return True
    if name.startswith("Attachments/") and (name.endswith((".ips", ".crash")) or name == "Attachments/manifest.json"):
        return True
    if name in (
        "NativeMethods.json", "protocol/ReferenceSuiteResults.json",
        "formula-recognition-bundle/Results.json",
        "native-bundle/RelocationResults.json",
        "complex/ComplexHyperbolicResults.json",
        "complex/ComplexElementaryResults.json",
        "complex/ComplexArithmeticResults.json",
    ):
        return True
    prefixes = ("native-student-ui/", "native-test-host/", "recognition-check/",
                "handwriting-diagnostics/", "native-crashes/", "distribution/",
                "debug-launch/", "native-offline/", "formula-recognition/",
                "formula-model-probe/", "rendering/", "native-format-roundtrip/")
    return name.startswith(prefixes) and name.endswith((".json", ".log", ".stdout", ".stderr", ".txt", ".ips", ".crash", ".axiom"))

def export_bytes(item, data):
    chunks = (len(data) + RAW_CHUNK - 1) // RAW_CHUNK
    emit("AXIOM_ORIGINAL_FILE", {**item, "chunkCount": chunks, "encoding": "base64"})
    for sequence in range(chunks):
        part = data[sequence * RAW_CHUNK:(sequence + 1) * RAW_CHUNK]
        emit("AXIOM_ORIGINAL_CHUNK", {"artifact": item["artifact"], "path": item["path"],
            "sequence": sequence, "base64": base64.b64encode(part).decode("ascii")})

def summarize(item, data):
    if item["path"].endswith(".xml"):
        root = ET.fromstring(data)
        cases = list(root.iter("testcase"))
        failures = [{"attributes": case.attrib, "messages": [
            ET.tostring(entry, encoding="unicode") for entry in case
            if entry.tag in ("failure", "error")]}
            for case in cases if any(entry.tag in ("failure", "error") for entry in case)]
        skipped = [{"attributes": case.attrib, "messages": [
            ET.tostring(entry, encoding="unicode") for entry in case if entry.tag == "skipped"]}
            for case in cases if any(entry.tag == "skipped" for entry in case)]
        targets = [case.attrib for case in cases if
            "NativePointReadoutTests" in case.get("classname", "") or
            "NativeStrokeRecognitionTests" in case.get("classname", "") or
            "ComplexHyperbolicTests" in case.get("classname", "")]
        emit("AXIOM_XUNIT", {**item, "root": root.tag, "attributes": root.attrib,
             "caseCount": len(cases), "failures": failures, "skipped": skipped,
             "targetCases": targets})
    elif item["path"].endswith((".json", ".axiom")):
        try:
            value = json.loads(data)
        except (UnicodeDecodeError, ValueError):
            return
        if len(data) <= 384 * 1024:
            emit("AXIOM_RECEIPT", {**item, "value": value})
        elif isinstance(value, dict):
            scalars = {key: entry for key, entry in value.items()
                       if isinstance(entry, (str, int, float, bool, type(None)))}
            for key in ("verificationIssues", "failedCases", "environment", "version",
                        "source", "error", "failure", "failures"):
                if key in value:
                    scalars[key] = value[key]
            counts = {}
            for key, entries in value.items():
                if isinstance(entries, list):
                    counts[key] = {"count": len(entries),
                        "passedTrue": sum(isinstance(entry, dict) and entry.get("passed") is True for entry in entries),
                        "passedFalse": sum(isinstance(entry, dict) and entry.get("passed") is False for entry in entries)}
                    failures = [entry for entry in entries if isinstance(entry, dict) and entry.get("passed") is False]
                    if failures:
                        counts[key]["failures"] = failures
                elif isinstance(entries, dict):
                    counts[key] = {"count": len(entries)}
            emit("AXIOM_RECEIPT_SUMMARY", {**item, "value": scalars, "collections": counts})

def main():
    plan = json.loads(PLAN_PATH.read_bytes())
    run = request("actions/runs/" + str(plan["sourceRun"]))
    if run["id"] != plan["sourceRun"] or run["head_sha"] != plan["sourceHead"] or run["status"] != "completed":
        raise ValueError("The reviewed source run has changed or has not completed")
    merge = request("git/commits/" + plan["sourceCheckout"])
    head = request("git/commits/" + plan["sourceHead"])
    if merge["tree"]["sha"] != plan["sourceTree"] or head["tree"]["sha"] != plan["sourceTree"]:
        raise ValueError("Source head and actual checkout tree are not the reviewed equal tree")
    OUTPUT.mkdir(parents=True)
    result = {"schemaVersion": 1, "sourceRun": plan["sourceRun"], "sourceHead": plan["sourceHead"],
              "sourceCheckout": plan["sourceCheckout"], "sourceTree": plan["sourceTree"],
              "sourceRunConclusion": run["conclusion"], "readerSucceeded": False,
              "readerCommit": os.environ.get("GITHUB_SHA"),
              "readerScriptSHA256": checksum(Path(__file__).read_bytes()),
              "readerPlanSHA256": checksum(PLAN_PATH.read_bytes()),
              "networkUsedByReader": True,
              "productTestsExecutedByReader": False, "nativeTestsExecutedByReader": False,
              "scope": "Original archive bytes, recorded receipts, and diagnostics only.",
              "jobs": [], "artifacts": []}
    for identifier in plan["jobs"]:
        metadata = request("actions/jobs/" + str(identifier))
        if metadata["run_id"] != plan["sourceRun"] or metadata["status"] != "completed":
            raise ValueError("A source job differs or has not completed")
        raw = request("actions/jobs/" + str(identifier) + "/logs", binary=True)
        name = "Job-" + str(identifier) + ".log"
        (OUTPUT / name).write_bytes(raw)
        entry = {"id": identifier, "name": metadata["name"], "conclusion": metadata["conclusion"],
                 "bytes": len(raw), "SHA256": checksum(raw), "file": name,
                 "steps": metadata["steps"], "utf8": raw.decode("utf-8").encode("utf-8") == raw}
        result["jobs"].append(entry)
        emit("AXIOM_JOB_LOG_IDENTITY", entry)
    (OUTPUT / "Run.json").write_text(json.dumps(run, indent=2) + "\n")
    for expected in plan["artifacts"]:
        identifier = expected["id"]
        metadata = request("actions/artifacts/" + str(identifier))
        if metadata.get("expired") or metadata["workflow_run"]["id"] != plan["sourceRun"] or metadata["workflow_run"]["head_sha"] != plan["sourceHead"]:
            raise ValueError("Artifact is expired or belongs to another source")
        if (metadata["name"] != expected["name"] or metadata["size_in_bytes"] != expected["bytes"]
                or metadata["digest"] != "sha256:" + expected["SHA256"]):
            raise ValueError("Source artifact metadata differs from the reviewed immutable plan")
        if expected.get("repositoryPath"):
            raw = (ROOT / expected["repositoryPath"]).read_bytes()
            transport = "existing repository archive"
        else:
            raw = request("actions/artifacts/" + str(identifier) + "/zip", binary=True)
            transport = "GitHub original artifact"
        if len(raw) != expected["bytes"] or checksum(raw) != expected["SHA256"]:
            raise ValueError("Downloaded or checked-in original archive bytes do not match metadata")
        (OUTPUT / (str(identifier) + ".zip")).write_bytes(raw)
        record = {**expected, "transport": transport, "publishedDigest": metadata["digest"],
                  "archiveBytesVerified": True, "entries": [], "selected": []}
        emit("AXIOM_ARCHIVE_IDENTITY", {key: value for key, value in record.items() if key not in ("entries", "selected")})
        with zipfile.ZipFile(io.BytesIO(raw)) as archive:
            for ordinal, info in enumerate(archive.infolist()):
                if info.is_dir():
                    continue
                entry = {"path": info.filename, "bytes": info.file_size, "CRC": info.CRC}
                record["entries"].append(entry)
                export_original = selected(info.filename)
                parse_receipt = info.filename.endswith(".json") and ".xcresult/" not in info.filename and "/Attachments/" not in info.filename
                if not export_original and not parse_receipt:
                    continue
                limit = MAX_ARCHIVE if Path(info.filename).name == "NativeResults.json" else MAX_SELECTED
                if info.file_size > limit:
                    record["selected"].append({**entry, "notRead": "Exceeds selected-file byte budget; retained in exact original ZIP.", "limit": limit})
                    continue
                data = archive.read(info)
                item = {"artifact": identifier, **entry, "SHA256": checksum(data)}
                # Never expand an untrusted archive member as a filesystem path.
                target = OUTPUT / str(identifier) / (str(ordinal) + "-" + Path(info.filename).name)
                target.parent.mkdir(exist_ok=True)
                target.write_bytes(data)
                item["savedPath"] = str(target.relative_to(ROOT))
                item["rawExported"] = export_original and len(data) <= MAX_SELECTED
                if export_original and not item["rawExported"]:
                    item["rawExportOmittedReason"] = "Large structured receipt; original bytes remain in exact ZIP, full parsed summary follows."
                record["selected"].append(item)
                if item["rawExported"]:
                    export_bytes(item, data)
                summarize(item, data)
        record["missingExpectedPaths"] = sorted(set(expected.get("expectedPaths", [])) - {canonical(entry["path"]) for entry in record["entries"]})
        emit("AXIOM_EXPECTED_MEMBERS", {"artifact": identifier, "missingExpectedPaths": record["missingExpectedPaths"]})
        result["artifacts"].append(record)
    result["readerSucceeded"] = True
    raw = (json.dumps(result, indent=2, ensure_ascii=False) + "\n").encode()
    (OUTPUT / "Readback.json").write_bytes(raw)
    emit("AXIOM_READBACK_INDEX", result)

if __name__ == "__main__":
    main()
