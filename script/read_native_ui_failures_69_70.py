#!/usr/bin/env python3
"""Recover original failed UI diagnostics without building or executing Axiom."""
import io
import json
from pathlib import Path
import zipfile
import read_build67_ci_evidence as original

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "artifacts/native-ui-original-readback"
selected = {}
reports = []
ordinary_emit = original.emit
ordinary_export = original.export_bytes

def capture(item, data):
    key = str(item["artifact"]) + "/" + original.canonical(item["path"])
    if key in selected:
        raise ValueError("Duplicate selected original")
    selected[key] = data

def limited_emit(label, value):
    if label in ("AXIOM_ARCHIVE_IDENTITY", "AXIOM_EXPECTED_MEMBERS"):
        ordinary_emit(label, value)

def select69(name):
    name = original.canonical(name)
    basename = Path(name).name
    return name.startswith("native-student-ui/") and basename in {
        "stat-failure.png", "stat-failure-accessibility.txt",
        "stat04-system-open-panel.png", "stat04-system-open-panel-accessibility.txt",
        "stat01-input-1.png", "stat01-input-1-accessibility.txt",
        "NativeStudentUIResults.json", "UIResults.json", "StatisticalUIResults.json",
        "manifest.json", "7898911B-4F2B-4386-AEC1-BD47B83D0A42.json"
    }

def select70(name):
    return ".xcresult/" not in name and name.endswith(
        (".json", ".log", ".txt", ".png", ".xctestrun", ".ips", ".crash"))

def main():
    original.export_bytes = capture
    original.emit = limited_emit
    original.summarize = lambda item, data: None
    for build, selector in ((69, select69), (70, select70)):
        original.PLAN_PATH = ROOT / ("Docs/Evidence/NativeUIFailures-69-70/ReaderPlan" + str(build) + ".json")
        original.OUTPUT = OUTPUT / str(build)
        original.selected = selector
        original.main()
        reports.append(json.loads((original.OUTPUT / "Readback.json").read_bytes()))
    must = {
        "18339897347/native-student-ui/stat-failure.png":
            "0765c9b645a2d1fa0ba3361fce48199082cc2f551bd1b1b5cc91715c3373ac9d",
        "18339897347/native-student-ui/stat-failure-accessibility.txt":
            "dbb006e5900e4345c7cf22dcbbad1dddf076c435882551b1c7a73af7c3b31186"
    }
    for path, digest in must.items():
        if path not in selected or original.checksum(selected[path]) != digest:
            raise ValueError("The selected failure file differs from its original XCTest attachment ledger")
    summary = {"schemaVersion": 1, "readerReports": reports,
               "selectedOriginals": [{"path": name, "bytes": len(data), "SHA256": original.checksum(data)}
                                     for name, data in selected.items()],
               "originalStudentAttachmentLedgerChecked": True,
               "productExecuted": False, "nativeTestsExecuted": False,
               "scope": "Exact existing failure screenshots, accessibility trees, original receipts and logs. No new UI result."}
    raw = (json.dumps(summary, indent=2) + "\n").encode()
    (OUTPUT / "Readback.json").write_bytes(raw)
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in selected.items():
            archive.writestr(name, data)
        archive.writestr("Reader/Readback.json", raw)
    data = buffer.getvalue()
    (OUTPUT / "SelectedOriginals.zip").write_bytes(data)
    ordinary_emit("AXIOM_UI_READBACK_SUMMARY", {
        "originalStudentAttachmentLedgerChecked": True,
        "selectedCount": len(selected), "readerSucceeded": all(x["readerSucceeded"] for x in reports),
        "productExecuted": False, "nativeTestsExecuted": False})
    original.emit = ordinary_emit
    ordinary_export({"artifact": "ui69-70", "path": "SelectedOriginals.zip",
                     "bytes": len(data), "SHA256": original.checksum(data),
                     "scope": "Selected original UI diagnostics plus reader metadata; not either whole official archive"}, data)

if __name__ == "__main__":
    main()
