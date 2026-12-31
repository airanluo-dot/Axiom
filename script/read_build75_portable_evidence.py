#!/usr/bin/env python3
"""Read exact Build 75 failed portable artifacts without rerunning any product."""
import io, json, os, zipfile
from pathlib import Path, PurePosixPath
import read_build67_ci_evidence as transport

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "artifacts/build75-portable-readback"
SOURCE = "8b6f40954c2ed392ef7839be9ec05658e3d81823"
TREE = "1f247f393cb4228f08cb9dfd7b995276bbd13d90"
FINGERPRINT = "634e0a2202a2fe318f267da4aa9f03e1806b17efc7c315fb2ae481cd81509893"
RUN, JOB, ARTIFACT = 52997986447, 164096764001, 18344216394
ARCHIVE_BYTES = 4264399
ARCHIVE_SHA256 = "039e86c3defe959a8fc8f2d71134b01cbfd452e9f7ff7043e5da8e8faa5531c8"
REQUIRED = {"portable-tests.xml", "portable-tests-swift-testing.xml",
            "protocol/ReferenceSuiteResults.json", "conic-area/ReferenceResults.json",
            "optimized/ConicAreaResults.json", "coverage/CoverageGateResults.json"}
KNOWN = {"portable-tests.xml":"edb335d2208fd8a13f9154bc90f72a4286e3206c9d420d7444f72e489d93eea8","portable-tests-swift-testing.xml":"c585b72e89a4d38bd5e4ba64ba25ea2e0dd51d49799136bbde43f273c5116cda","protocol/ReferenceSuiteResults.json":"6f7993ab6550feacc0a52fe63b86756933217c776e3fb0473b3f91da5e8eb6b5"}

def require(condition, message):
    if not condition:
        raise ValueError(message)

def main():
    run = transport.request("actions/runs/" + str(RUN))
    job = transport.request("actions/jobs/" + str(JOB))
    require(run["id"] == RUN and run["head_sha"] == SOURCE, "Source run mismatch")
    require(job["run_id"] == RUN and job["status"] == "completed"
            and job["conclusion"] == "failure", "Expected original failed job is absent")
    commit = transport.request("git/commits/" + SOURCE)
    require(commit["tree"]["sha"] == TREE, "Source tree differs")
    metadata = transport.request("actions/artifacts/" + str(ARTIFACT))
    require(not metadata["expired"] and metadata["workflow_run"]["id"] == RUN
            and metadata["workflow_run"]["head_sha"] == SOURCE, "Artifact identity differs")
    require(metadata["size_in_bytes"] == ARCHIVE_BYTES
            and metadata["digest"] == "sha256:" + ARCHIVE_SHA256, "Artifact metadata differs")
    original = transport.request("actions/artifacts/" + str(ARTIFACT) + "/zip", binary=True)
    require(len(original) == ARCHIVE_BYTES and transport.checksum(original) == ARCHIVE_SHA256,
            "Whole original archive bytes differ")
    OUTPUT.mkdir(parents=True)
    (OUTPUT / "OriginalArtifact.zip").write_bytes(original)
    selected, members, seen = {}, [], set()
    with zipfile.ZipFile(io.BytesIO(original)) as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            name = transport.canonical(info.filename)
            require(name not in seen and not PurePosixPath(name).is_absolute()
                    and ".." not in PurePosixPath(name).parts, "Ambiguous member path")
            seen.add(name)
            members.append({"path": info.filename, "bytes": info.file_size, "CRC": info.CRC})
            wanted = (name in REQUIRED or name == "protocol/reference-logs/test_conic_area_reference.log"
                      or (name.startswith(("optimized/", "conic-area/", "complex-matrix-rref/"))
                          and name.endswith(".json")))
            if not wanted:
                continue
            require(info.file_size <= transport.MAX_SELECTED, "Selected file too large")
            data = archive.read(info)
            require(len(data) == info.file_size, "Decoded member size differs")
            if name in KNOWN:
                require(transport.checksum(data) == KNOWN[name], "Original log-envelope digest differs")
            selected[name] = data
    require(REQUIRED <= selected.keys(), "Required original members absent")
    suite = json.loads(selected["protocol/ReferenceSuiteResults.json"])
    require(suite["sourceCommit"] == SOURCE and suite["sourceFingerprint"] == FINGERPRINT
            and suite["worktreeChanges"] == [] and suite["passed"] is False, "Original suite identity differs")
    require(len(suite["results"]) == 75 and len({r["script"] for r in suite["results"]}) == 75,
            "Original registered suite count differs")
    failed_suites = [r for r in suite["results"] if r["exitCode"] != 0]
    require([r["script"] for r in failed_suites] == ["script/test_conic_area_reference.py"],
            "Observed original failure set differs")
    area = []
    for path in ("conic-area/ReferenceResults.json", "optimized/ConicAreaResults.json"):
        receipt = json.loads(selected[path])
        require(receipt["sourceCommit"] == SOURCE and receipt["sourceFingerprint"] == FINGERPRINT
                and receipt["worktreeChanges"] == [], "Original area source differs")
        require(receipt["caseCount"] == 38 and receipt["cliPassed"] == 38
                and receipt["mcpPassed"] == 37 and receipt["passed"] is False,
                "Original area observed counts differ")
        rows = receipt["results"]
        require(len(rows) == 38 and len({r["id"] for r in rows}) == 38, "Original case identities differ")
        failures = [r for r in rows if not (r.get("cliPassed") is True and r.get("mcpPassed") is True)]
        area.append({"path": path, "bytes": len(selected[path]),
                     "SHA256": transport.checksum(selected[path]), "caseCount": 38,
                     "cliPassed": 38, "mcpPassed": 37, "failures": failures,
                     "binarySHA256": receipt["binarySHA256"],
                     "recordedBinaryDirectory": receipt.get("binaryDirectory"),
                     "recordedBinaryPaths": receipt.get("binaryPaths")})
    report = {"schemaVersion": 1, "readerCommit": os.environ.get("GITHUB_SHA"),
              "sourceRun": RUN, "sourceJob": JOB, "sourceCommit": SOURCE,
              "sourceTree": TREE, "sourceFingerprint": FINGERPRINT,
              "originalJobConclusion": job["conclusion"],
              "originalArchive": {"id": ARTIFACT, "bytes": len(original),
                                  "SHA256": transport.checksum(original)},
              "wholeArchiveBytesVerified": True, "artifactExpired": metadata["expired"],
              "failedSuites": failed_suites, "area": area,
              "selectedOriginals": [{"path": p, "bytes": len(b), "SHA256": transport.checksum(b)}
                                    for p, b in selected.items()],
              "scope": "Original failed portable result byte readback only. Original failures remain failures.",
              "productExecution": False, "swiftExecution": False, "nativeExecution": False}
    report_data = (json.dumps(report, indent=2) + "\n").encode()
    (OUTPUT / "Readback.json").write_bytes(report_data)
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for p, b in selected.items():
            archive.writestr(p, b)
        archive.writestr("Reader/Readback.json", report_data)
        archive.writestr("Reader/OriginalArtifactMetadata.json", json.dumps(metadata, indent=2)+"\n")
        archive.writestr("Reader/OriginalMembers.json", json.dumps(members, indent=2)+"\n")
    data = output.getvalue()
    (OUTPUT / "SelectedOriginals.zip").write_bytes(data)
    item = {"artifact": ARTIFACT, "path": "SelectedOriginals.zip", "bytes": len(data),
            "SHA256": transport.checksum(data), "scope": "Selected original subset with explicit reader metadata"}
    transport.emit("AXIOM_PORTABLE75_READBACK", report)
    transport.export_bytes(item, data)

if __name__ == "__main__":
    main()
