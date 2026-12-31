#!/usr/bin/env python3
"""Read exact original Build 75 native reports; never execute the product."""
import io
import json
import os
from pathlib import Path, PurePosixPath
import zipfile
import xml.etree.ElementTree as ET
import read_build67_ci_evidence as transport

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "artifacts/native75-originals-readback"
SOURCE = "8b6f40954c2ed392ef7839be9ec05658e3d81823"
TREE = "1f247f393cb4228f08cb9dfd7b995276bbd13d90"
RUN, JOB = 52997986447, 164096764516
TARGETS = [
  {
    "id": 18345393364,
    "name": "Axiom-native-mathematical-diagnostics-8b6f40954c2ed392ef7839be9ec05658e3d81823",
    "bytes": 134770,
    "sha256": "c34d438e253f9b0c853d5681775257080cd66a067e10573a83bf04ceb1cb3142"
  },
  {
    "id": 18345234827,
    "name": "Axiom-native-package-reports-8b6f40954c2ed392ef7839be9ec05658e3d81823",
    "bytes": 7438203,
    "sha256": "1a9c54e3c9235c5ec2eb91cbdfabc4ef5e01f5fec9bee38011a1966f1af89555"
  }
]

# Limit log transport to original diagnostic receipts and test XML.
# Full archives remain verified and retained as artifacts; no product is rerun.
SELECTED_PATHS = {
    "native-tests.xml", "native-tests-swift-testing.xml", "NativeMethods.json",
    "NativeTestEvidence.json", "native-bundle/RelocationResults.json",
    "formula-recognition-bundle/Results.json", "handwriting-diagnostics/Results.json",
    "protocol/ReferenceSuiteResults.json",
    "protocol/reference-logs/test_conic_area_reference.log",
    "complex/ComplexHyperbolicResults.json",
    "complex-matrix-inverse/ReferenceResults.json",
    "complex-matrix-determinant/ReferenceResults.json",
    "complex-matrix-unified/ReferenceResults.json",
    "centered-affine/ReferenceResults.json",
    "native-format-roundtrip/NativeResults.json",
}
def is_selected(name):
    return (name in SELECTED_PATHS or
            (name.startswith(("native-offline/", "native-test-host/", "native-component-host/", "distribution/"))
             and name.endswith(".json")))

def require(condition, message):
    if not condition:
        raise ValueError(message)

def main():
    run = transport.request("actions/runs/" + str(RUN))
    job = transport.request("actions/jobs/" + str(JOB))
    commit = transport.request("git/commits/" + SOURCE)
    require(run["id"] == RUN and run["head_sha"] == SOURCE, "Source run mismatch")
    require(job["run_id"] == RUN and job["id"] == JOB, "Source job mismatch")
    require(commit["tree"]["sha"] == TREE, "Source tree differs")
    OUTPUT.mkdir(parents=True)
    selected, artifacts, observations = {}, [], []
    for target in TARGETS:
        metadata = transport.request("actions/artifacts/" + str(target["id"]))
        require(not metadata["expired"] and metadata["workflow_run"]["id"] == RUN
                and metadata["workflow_run"]["head_sha"] == SOURCE, "Artifact source differs")
        require(metadata["name"] == target["name"] and metadata["size_in_bytes"] == target["bytes"]
                and metadata["digest"] == "sha256:" + target["sha256"], "Artifact metadata differs")
        original = transport.request("actions/artifacts/" + str(target["id"]) + "/zip", binary=True)
        require(len(original) == target["bytes"] and transport.checksum(original) == target["sha256"],
                "Whole original archive bytes differ")
        (OUTPUT / (str(target["id"]) + "-OriginalArtifact.zip")).write_bytes(original)
        members, seen, chosen = [], set(), []
        with zipfile.ZipFile(io.BytesIO(original)) as archive:
            for item in archive.infolist():
                if item.is_dir():
                    continue
                name = transport.canonical(item.filename)
                require(name not in seen and not PurePosixPath(name).is_absolute()
                        and ".." not in PurePosixPath(name).parts, "Ambiguous member path")
                seen.add(name)
                wanted = (".xcresult/" not in name and is_selected(name)
                          and item.file_size <= transport.MAX_SELECTED)
                members.append({"path": item.filename, "bytes": item.file_size, "CRC": item.CRC,
                                "selected": wanted})
                if not wanted:
                    continue
                data = archive.read(item)
                require(len(data) == item.file_size, "Decoded original member size differs")
                output_path = str(target["id"]) + "/" + name
                selected[output_path] = data
                descriptor = {"path": output_path, "originalPath": item.filename,
                              "bytes": len(data), "SHA256": transport.checksum(data)}
                chosen.append(descriptor)
                if name.endswith(".xml"):
                    try:
                        xml = ET.fromstring(data)
                        cases = list(xml.iter("testcase"))
                        observations.append({"path": output_path, "kind": "original-xunit",
                            "cases": len(cases), "uniqueIdentities": len({(c.get("classname"), c.get("name")) for c in cases}),
                            "failed": sum(c.find("failure") is not None for c in cases),
                            "errors": sum(c.find("error") is not None for c in cases),
                            "skipped": sum(c.find("skipped") is not None for c in cases)})
                    except ET.ParseError as error:
                        observations.append({"path": output_path, "parseError": str(error)})
                elif name.endswith(".json"):
                    try:
                        value = json.loads(data)
                        if isinstance(value, dict):
                            keys = ("sourceCommit", "sourceFingerprint", "passed", "caseCount", "cliPassed",
                                    "mcpPassed", "nativeUIExecuted", "version", "scope")
                            observations.append({"path": output_path, "kind": "original-json",
                                "keys": list(value), "recordedFields": {k: value[k] for k in keys if k in value}})
                    except (ValueError, UnicodeError) as error:
                        observations.append({"path": output_path, "parseError": str(error)})
        require(chosen, "No original diagnostic members selected")
        artifacts.append({"metadata": metadata, "wholeArchiveBytesVerified": True,
                          "archiveBytes": len(original), "archiveSHA256": transport.checksum(original),
                          "originalMembers": members, "selectedOriginals": chosen})
    report = {"schemaVersion": 1, "readerCommit": os.environ.get("GITHUB_SHA"),
        "sourceRun": RUN, "sourceJob": JOB, "sourceCommit": SOURCE, "sourceTree": TREE,
        "originalJobStatusAtRead": job["status"], "originalJobConclusionAtRead": job["conclusion"],
        "artifacts": artifacts, "observations": observations,
        "scope": "Byte readback of existing original native mathematical and package reports. Recorded fields are observations, not current-source acceptance.",
        "productExecution": False, "swiftExecution": False, "nativeExecution": False}
    report_data = (json.dumps(report, indent=2) + "\n").encode()
    (OUTPUT / "Readback.json").write_bytes(report_data)
    archive_output = io.BytesIO()
    with zipfile.ZipFile(archive_output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path, data in selected.items():
            archive.writestr(path, data)
        archive.writestr("Reader/Readback.json", report_data)
    data = archive_output.getvalue()
    (OUTPUT / "SelectedOriginals.zip").write_bytes(data)
    item = {"artifact": "native75-two-original-archives", "path": "SelectedOriginals.zip",
            "bytes": len(data), "SHA256": transport.checksum(data)}
    transport.emit("AXIOM_NATIVE75_READBACK", {"source": SOURCE, "jobStatus": job["status"],
        "jobConclusion": job["conclusion"], "archivesVerified": len(artifacts),
        "selectedMembers": len(selected), "observations": observations})
    transport.export_bytes(item, data)

if __name__ == "__main__":
    main()
