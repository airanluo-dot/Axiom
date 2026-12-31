#!/usr/bin/env python3
"""Read immutable Build 72 portable evidence; never execute the product."""
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import zipfile
import read_build67_ci_evidence as transport

ROOT = Path(__file__).resolve().parents[1]
PLAN = ROOT / "Docs/Evidence/PortableCore-a9ec8d0/ReaderPlan.json"
OUTPUT = ROOT / "artifacts/build72-portable-readback"

def require(condition, message):
    if not condition:
        raise ValueError(message)

def main():
    plan = json.loads(PLAN.read_bytes())
    run = transport.request("actions/runs/" + str(plan["sourceRun"]))
    job = transport.request("actions/jobs/" + str(plan["sourceJob"]))
    require(run["id"] == plan["sourceRun"] and run["head_sha"] == plan["sourceHead"],
            "Source run identity differs")
    require(job["run_id"] == plan["sourceRun"] and job["status"] == "completed"
            and job["conclusion"] == "success", "Portable job has not succeeded")
    for commit in (plan["sourceHead"], plan["sourceCheckout"]):
        observed = transport.request("git/commits/" + commit)
        require(observed["tree"]["sha"] == plan["sourceTree"], "Reviewed source trees differ")
    expected = plan["artifact"]
    metadata = transport.request("actions/artifacts/" + str(expected["id"]))
    require(not metadata["expired"] and metadata["workflow_run"]["id"] == plan["sourceRun"]
            and metadata["workflow_run"]["head_sha"] == plan["sourceHead"],
            "Artifact source or expiry differs")
    require(metadata["name"] == expected["name"] and metadata["size_in_bytes"] == expected["bytes"]
            and metadata["digest"] == "sha256:" + expected["SHA256"],
            "Original artifact metadata differs")
    original = transport.request("actions/artifacts/" + str(expected["id"]) + "/zip", binary=True)
    require(len(original) == expected["bytes"] and transport.checksum(original) == expected["SHA256"],
            "Original archive byte length or digest differs")
    OUTPUT.mkdir(parents=True)
    (OUTPUT / "OriginalArtifact.zip").write_bytes(original)
    selected = {}
    members = []
    wanted = set(plan["requiredPaths"]) | set(plan["optionalPaths"])
    with zipfile.ZipFile(io.BytesIO(original)) as archive:
        seen = set()
        for info in archive.infolist():
            if info.is_dir():
                continue
            name = transport.canonical(info.filename)
            require(name not in seen and not PurePosixPath(name).is_absolute()
                    and ".." not in PurePosixPath(name).parts, "Ambiguous archive member")
            seen.add(name)
            members.append({"path": info.filename, "bytes": info.file_size, "CRC": info.CRC})
            if name not in wanted:
                continue
            require(info.file_size <= transport.MAX_SELECTED, "Selected member exceeds explicit byte budget")
            data = archive.read(info)
            require(len(data) == info.file_size, "Selected member length differs")
            if name in plan["knownSHA256"]:
                require(transport.checksum(data) == plan["knownSHA256"][name],
                        "Original member differs from independently decoded job log: " + name)
            selected[name] = data
    require(set(plan["requiredPaths"]) <= selected.keys(), "Missing required original member")
    suite = json.loads(selected["protocol/ReferenceSuiteResults.json"])
    require(suite["sourceCommit"] == plan["sourceCheckout"]
            and suite["sourceFingerprint"] == plan["sourceFingerprint"]
            and suite["worktreeChanges"] == [] and suite["passed"] is True, "Suite identity/outcome differs")
    require(len(suite["results"]) == 73
            and len({row["script"] for row in suite["results"]}) == 73
            and all(row["exitCode"] == 0 for row in suite["results"]), "Suite results differ")
    summaries = []
    hashes = None
    for name, count in (("PrecisionResults.json", 95), ("LinearAlgebraResults.json", 16),
                        ("ListControlResults.json", 32), ("CollectionResults.json", 19)):
        path = "optimized/" + name
        receipt = json.loads(selected[path])
        require(receipt["sourceCommit"] == plan["sourceCheckout"]
                and receipt["sourceFingerprint"] == plan["sourceFingerprint"]
                and receipt["worktreeChanges"] == [], "Optimized source identity differs: " + path)
        require(receipt.get("baselineOnly", False) is False and receipt.get("failedCases") == []
                and receipt.get("verificationIssues", []) == [], "Optimized verification failed: " + path)
        rows = receipt["results"]
        require(receipt["caseCount"] == count and len(rows) == count
                and len({row["id"] for row in rows}) == count
                and all(row["cliPassed"] is True and row["mcpPassed"] is True for row in rows),
                "Optimized result counts differ: " + path)
        require(receipt.get("passed", True) is True, "Optimized overall result differs: " + path)
        actual = receipt["binarySHA256"]
        require(set(actual) == {"axiom", "axiom-mcp"}
                and all(re.fullmatch("[0-9a-f]{64}", value) for value in actual.values()),
                "Missing recorded executable digests")
        require(hashes is None or hashes == actual, "Optimized suites recorded different executable bytes")
        hashes = actual
        require("release" in Path(receipt["binaryDirectory"]).parts,
                "Receipt did not use the actual optimized helper directory")
        for before, after in (("sourceFingerprint", "sourceFingerprintAfter"),
                              ("binarySHA256", "binarySHA256After")):
            if after in receipt:
                require(receipt[before] == receipt[after], "Source/executable changed: " + path)
        summaries.append({"path": path, "bytes": len(selected[path]),
                          "SHA256": transport.checksum(selected[path]), "caseCount": count,
                          "cliPassed": sum(row["cliPassed"] for row in rows),
                          "mcpPassed": sum(row["mcpPassed"] for row in rows),
                          "caseIDs": [row["id"] for row in rows],
                          "binaryDirectory": receipt["binaryDirectory"], "binarySHA256": actual,
                          "fixtureSHA256": receipt["fixtureSHA256"],
                          "version": receipt.get("version", receipt.get("executableVersion")),
                          "failedCases": receipt["failedCases"],
                          "verificationIssues": receipt.get("verificationIssues", [])})
    gate = json.loads(selected["coverage/CoverageGateResults.json"])
    require(gate["sourceFingerprint"] == plan["sourceFingerprint"], "Coverage receipt source differs")
    require(gate["originalRequirementCount"] == 358 and gate["actualIncompleteRequirementCount"] == 358
            and gate["caseCount"] == 16 and gate["passed"] == 16, "Original strict coverage results differ")
    commands = gate["actualRepositoryCommands"]
    require(any(row["command"] == "python3 -B script/release_gate.py" and row["exitCode"] == 1
                and row["stderr"].startswith("Release blocked: full scope lacks acceptance evidence: ")
                for row in commands), "Actual strict publication gate was not blocked")
    report = {"schemaVersion": 1, "readerCommit": os.environ.get("GITHUB_SHA"),
              "readerScriptSHA256": transport.checksum(Path(__file__).read_bytes()),
              "readerPlanSHA256": transport.checksum(PLAN.read_bytes()),
              "sourceRun": plan["sourceRun"], "sourceJob": plan["sourceJob"],
              "sourceHead": plan["sourceHead"], "sourceCheckout": plan["sourceCheckout"],
              "sourceTree": plan["sourceTree"], "sourceFingerprint": plan["sourceFingerprint"],
              "sourceRunObservedStatus": run["status"], "sourceRunObservedConclusion": run["conclusion"],
              "portableJobConclusion": job["conclusion"], "originalArchive": expected,
              "originalArchiveBytesVerified": True, "originalMemberCount": len(members),
              "selectedOriginals": [{"path": name, "bytes": len(data), "SHA256": transport.checksum(data)}
                                    for name, data in selected.items()],
              "optimized": summaries, "strictCoverageCaseCount": 16,
              "actualReleaseBlocked": True, "originalFinalAcceptancePending": 358,
              "productExecution": False, "swiftExecution": False, "nativeExecution": False,
              "originalBinaryFilesRehashedByReader": False,
              "recordedBinaryHashesEqualAcrossFourOriginalSuites": True,
              "scope": plan["scope"]}
    report_data = (json.dumps(report, indent=2, ensure_ascii=False) + "\n").encode()
    (OUTPUT / "Readback.json").write_bytes(report_data)
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as subset:
        for name, data in selected.items():
            subset.writestr(name, data)
        subset.writestr("Reader/Readback.json", report_data)
        subset.writestr("Reader/OriginalArtifactMetadata.json", json.dumps(metadata, indent=2) + "\n")
        subset.writestr("Reader/OriginalMembers.json", json.dumps(members, indent=2) + "\n")
    data = buffer.getvalue()
    (OUTPUT / "SelectedOriginals.zip").write_bytes(data)
    item = {"artifact": expected["id"], "path": "SelectedOriginals.zip", "bytes": len(data),
            "SHA256": transport.checksum(data),
            "scope": "Selected original members plus explicit reader metadata; not the complete official archive"}
    transport.emit("AXIOM_PORTABLE72_READBACK", report)
    transport.export_bytes(item, data)

if __name__ == "__main__":
    main()
