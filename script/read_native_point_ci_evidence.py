#!/usr/bin/env python3
"""Read checked-in original native artifacts; never run the product or change its files."""
import base64
import hashlib
import io
import json
from pathlib import Path
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "artifacts/native-point-evidence-readback"
ARCHIVES = [
    ("Docs/Evidence/Cloud-Student-92d1709.zip", 11301944, "cd5ce91601750d735a8f60422680edec5453b57b2bd6b29ac6cecb9f44bd77c8"),
    ("Docs/Evidence/Cloud-NativeFormat-92d1709.zip", 7474414, "c0af4f29ace1867897b9d580e6662633bde6adc92818313fdbf2f129fc86a6fd"),
]


def emit(label, value):
    print(label + " " + json.dumps(value, ensure_ascii=False), flush=True)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    index = {"schemaVersion": 1, "sourceCommit": "92d1709695eb16faadb61fb6d9ad1d68a7c61653",
             "sourceRun": 52936835735, "sourceRunConclusion": "failure",
             "readerSucceeded": False, "networkUsedByReader": False,
             "scope": "Read and hash original repository archives only. No product or native test execution.",
             "archives": []}
    for name, count, expected in ARCHIVES:
        emit("AXIOM_READBACK_STAGE", {"stage": "read-local-archive", "path": name})
        raw = (ROOT / name).read_bytes()
        checksum = hashlib.sha256(raw).hexdigest()
        if len(raw) != count or checksum != expected:
            raise RuntimeError("Checked-in original archive differs from the published artifact identity: " + name)
        entry = {"path": name, "bytes": len(raw), "SHA256": checksum, "entries": [], "selected": []}
        emit("AXIOM_ARCHIVE_IDENTITY", {k: v for k, v in entry.items() if k not in ("entries", "selected")})
        with zipfile.ZipFile(io.BytesIO(raw)) as archive:
            for info in archive.infolist():
                entry["entries"].append({"path": info.filename, "bytes": info.file_size})
                short = Path(info.filename).name
                if info.is_dir() or ".xcresult/" in info.filename or "/Attachments/" in info.filename:
                    continue
                choose = (short in ("failure.png", "99-final-ui-state.png", "failure-accessibility.txt",
                                    "99-final-ui-state-accessibility.txt", "UIResults.json", "ReadbackResults.json",
                                    "NativeStudentUIResults.json", "NativeResults.json")
                          or info.filename.endswith(".xml")
                          or ("test-without-building" in short and info.filename.endswith((".log", ".stdout", ".stderr"))))
                if not choose:
                    continue
                if info.file_size > 8 * 1024 * 1024:
                    entry["selected"].append({"path": info.filename, "notRead": "Over 8 MiB selected-file limit"})
                    continue
                data = archive.read(info)
                item = {"archive": name, "path": info.filename, "bytes": len(data),
                        "SHA256": hashlib.sha256(data).hexdigest()}
                destination = OUTPUT / ("selected-" + str(len(index["archives"])) + "-" + str(len(entry["selected"])) + "-" + short)
                destination.write_bytes(data)
                item["savedPath"] = str(destination.relative_to(ROOT))
                entry["selected"].append(item)
                if short.endswith(".png"):
                    emit("AXIOM_PNG", {**item, "base64": base64.b64encode(data).decode("ascii")})
                elif short.endswith(".xml"):
                    root = ET.fromstring(data)
                    cases = list(root.iter("testcase"))
                    emit("AXIOM_XUNIT", {**item, "root": root.tag, "attributes": root.attrib,
                        "caseCount": len(cases), "cases": [c.attrib for c in cases],
                        "failures": [{"attributes": c.attrib, "messages": [ET.tostring(e, encoding="unicode")
                                     for e in c if e.tag in ("failure", "error")]}
                                     for c in cases if any(e.tag in ("failure", "error") for e in c)],
                        "skipped": sum(any(e.tag == "skipped" for e in c) for c in cases)})
                elif short.endswith(".json"):
                    value = json.loads(data)
                    if short == "NativeResults.json":
                        summary = {k: v for k, v in value.items() if not isinstance(v, (list, dict))}
                        for key in ("verificationIssues", "failedCases", "environment", "version", "source"):
                            if key in value:
                                summary[key] = value[key]
                        collections = {k: {"type": type(v).__name__, "count": len(v)}
                                       for k, v in value.items() if isinstance(v, (list, dict))}
                        emit("AXIOM_RECEIPT_SUMMARY", {**item, "value": summary, "collections": collections})
                    else:
                        emit("AXIOM_RECEIPT", {**item, "value": value})
                else:
                    text = data.decode("utf-8")
                    emit("AXIOM_TEXT", {**item, "text": text[-220000:], "printedTailOnly": len(text) > 220000})
        index["archives"].append(entry)
    index["readerSucceeded"] = True
    (OUTPUT / "Readback.json").write_text(json.dumps(index, ensure_ascii=False, indent=2) + "\n")
    emit("AXIOM_READBACK_INDEX", index)


if __name__ == "__main__":
    main()
