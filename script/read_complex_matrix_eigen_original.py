#!/usr/bin/env python3
"""Read the fixed original eigen run and validate its existing inverse replies.

No Swift compiler, C compiler or Axiom process is invoked. The original failed
receipt remains byte-identical. The upgraded assertion is applied separately.
"""
import copy
import io
import json
import os
from pathlib import Path, PurePosixPath
import traceback
import xml.etree.ElementTree as ET
import zipfile

import collect_complex_matrix_eigen_evidence as collector
import read_build67_ci_evidence as transport
import test_complex_matrix_inverse_reference as inverse
from test_formula_context_reference import git_metadata

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "artifacts/complex-matrix-eigen-readback"
SOURCE = "209ffea32c78e2b9fdf5295960d803f67a0d4906"
TREE = "1db7f5fea63eeb0ccca21d0000aa869e93ab571b"
FIXED_SOURCE = "3a6574c0d2bf6455b2d9bb2720cd784070df55e6"
FINGERPRINT = "6e7f7c29c35b0ecb26a6e6f05709cddb7a4e0629cb4694b12c5d17bc3668d42c"
RUN, JOB = 53004247972, 164117867210
ARTIFACT = {
    "id": 18346356236,
    "name": "ComplexMatrixEigen-209ffea32c78e2b9fdf5295960d803f67a0d4906",
    "bytes": 1896634,
    "sha256": "731972c2bf9cd8115d696c00c84e142a6a4f0f7a7a4917dbb264e83b10d62b4a",
}
RAW_SHA = "baf745780d128de1396e9b69f0a932c12af457fa3055bef13bbcd62bbbae06a7"
SELECTED = "complex-matrix-inverse/ReferenceResults.json"
TRANSITION_ID = "unimplemented-complex-eigen-stays-explicit"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load_json(data):
    # Preserve a valid -0 numeric spelling in the original replies.
    return json.loads(data, parse_int=lambda token: -0.0 if token == "-0" else int(token))


def original_bytes(relative):
    return collector.git_bytes(FIXED_SOURCE, relative)


def validate_source():
    current = git_metadata("rev-parse", "HEAD")
    require(current == os.environ["GITHUB_SHA"], "Reader checkout does not match its run")
    differences = git_metadata("diff", "--name-only", SOURCE, "--",
                               "Sources", "Tests", "Package.swift", "Package.resolved",
                               "ThirdParty", "Schema", "Schemas")
    require(not differences, "Readback changed product sources or XCTest inputs")
    trees = {}
    for path in ("Sources", "Tests"):
        old = git_metadata("rev-parse", SOURCE + ":" + path)
        new = git_metadata("rev-parse", "HEAD:" + path)
        require(old == new, "Product/test tree changed: " + path)
        trees[path] = old
    fixed, transitions = {}, {}
    for path in collector.FIXED_PATHS:
        data = (ROOT / path).read_bytes()
        require(data == original_bytes(path), "Fixed original input/checker changed: " + path)
        fixed[path] = transport.checksum(data)
    for path in collector.TRANSITION_PATHS:
        before = original_bytes(path).decode()
        target = before
        for left, right in collector.TRANSITION_REPLACEMENTS.get(path, []):
            require(target.count(left) == 1, "Missing/duplicate explicit transition: " + path)
            target = target.replace(left, right)
        actual = (ROOT / path).read_bytes()
        require(actual == target.encode(), "Changes exceed the declared capability upgrade: " + path)
        transitions[path] = {"beforeSHA256": transport.checksum(before.encode()),
                             "afterSHA256": transport.checksum(actual)}
    return {"readerCommit": current, "productCommit": SOURCE, "productAndTestTrees": trees,
            "productDifferences": [], "fixedOriginalSHA256": fixed,
            "explicitCapabilityTransitions": transitions}


def validate_retained_eigen_run():
    base = ROOT / "Docs/Evidence"
    manifest = json.loads((base / "ComplexMatrixEigen-209ffea.json").read_bytes())
    require(manifest["sourceCommit"] == SOURCE and manifest["sourceFingerprint"] == FINGERPRINT
            and manifest["overallPassed"] is False, "Retained original run identity differs")
    mapping = {"job": "-Job.log", "receipt": "-ValidationResults.json",
               "eigenReference": "-ReferenceResults.json", "eigenABI": "-ABIResults.json",
               "xml": "-Tests.xml"}
    originals = {}
    for key, suffix in mapping.items():
        data = (base / ("ComplexMatrixEigen-209ffea" + suffix)).read_bytes()
        require(transport.checksum(data) == manifest["rawSHA256"][key],
                "Original mathematical evidence bytes differ: " + key)
        originals[key] = data
    receipt = json.loads(originals["receipt"])
    require(receipt["sourceCommit"] == SOURCE and receipt["sourceFingerprint"] == FINGERPRINT
            and receipt["passed"] is False and receipt["verificationIssues"] == [
                "A fixed mathematical reference failed: artifacts/complex-matrix-inverse/ReferenceResults.json"],
            "Original overall failure must remain recorded")
    cases = list(ET.fromstring(originals["xml"]).iter("testcase"))
    identities = [item.get("classname", "") + "." + item.get("name", "") for item in cases]
    require(len(cases) == 96 and set(identities) == collector.EXPECTED_IDS
            and all(not any(child.tag in ("failure", "error", "skipped") for child in item)
                    for item in cases), "Original 96 method evidence is incomplete")
    reference, native = json.loads(originals["eigenReference"]), json.loads(originals["eigenABI"])
    require(reference["sourceCommit"] == SOURCE and reference["sourceFingerprint"] == FINGERPRINT
            and reference["caseCount"] == reference["cliPassed"] == reference["mcpPassed"] == 56
            and reference["passed"] is True and not reference["verificationIssues"],
            "Original 56 actual protocol references differ")
    require(native["sourceCommit"] == SOURCE and native["sourceFingerprint"] == FINGERPRINT
            and native["caseCount"] == native["passedCount"] == 64
            and native["passed"] is True and not native["verificationIssues"],
            "Original 64 actual native ABI results differ")
    inverse_entry = next(item for item in receipt["referenceChecks"]
                         if item["path"] == "artifacts/complex-matrix-inverse/ReferenceResults.json")
    require(inverse_entry["sha256"] == RAW_SHA and inverse_entry["caseCount"] == 32
            and inverse_entry["cliPassed"] == inverse_entry["mcpPassed"] == 31,
            "Original inverse failure summary differs")
    return {"originalRunPassed": False, "originalXCTestCount": 96,
            "originalXCTestPassed": 96, "originalEigenCases": 56,
            "originalEigenCLIPassed": 56, "originalEigenMCPPassed": 56,
            "originalEigenABI": 64, "originalEigenABIPassed": 64,
            "rawSHA256": manifest["rawSHA256"]}, inverse_entry


def read_original():
    run = transport.request("actions/runs/" + str(RUN))
    job = transport.request("actions/jobs/" + str(JOB))
    commit = transport.request("git/commits/" + SOURCE)
    require(run["id"] == RUN and run["head_sha"] == SOURCE and run["status"] == "completed"
            and run["conclusion"] == "failure", "Original run identity/conclusion differs")
    require(job["run_id"] == RUN and job["id"] == JOB and job["status"] == "completed"
            and job["conclusion"] == "failure", "Original job identity/conclusion differs")
    require(commit["tree"]["sha"] == TREE, "Original source tree differs")
    metadata = transport.request("actions/artifacts/" + str(ARTIFACT["id"]))
    require(not metadata["expired"] and metadata["workflow_run"]["id"] == RUN
            and metadata["workflow_run"]["head_sha"] == SOURCE, "Original artifact source differs")
    require(metadata["name"] == ARTIFACT["name"] and metadata["size_in_bytes"] == ARTIFACT["bytes"]
            and metadata["digest"] == "sha256:" + ARTIFACT["sha256"], "Original artifact metadata differs")
    data = transport.request("actions/artifacts/" + str(ARTIFACT["id"]) + "/zip", binary=True)
    require(len(data) == ARTIFACT["bytes"] and transport.checksum(data) == ARTIFACT["sha256"],
            "Whole original archive bytes differ")
    (OUTPUT / "OriginalArtifact.zip").write_bytes(data)
    matches, members, seen = [], [], set()
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for item in archive.infolist():
            if item.is_dir():
                continue
            name = transport.canonical(item.filename)
            require(name not in seen and not PurePosixPath(name).is_absolute()
                    and ".." not in PurePosixPath(name).parts, "Ambiguous archive member")
            seen.add(name)
            members.append({"path": item.filename, "bytes": item.file_size, "CRC": item.CRC})
            if name == SELECTED:
                require(item.file_size <= 4 * 1024 * 1024, "Original receipt exceeds readback budget")
                original = archive.read(item)
                require(len(original) == item.file_size and transport.checksum(original) == RAW_SHA,
                        "Original inverse receipt bytes differ from original collector")
                matches.append((item.filename, original))
    require(len(matches) == 1, "Original inverse receipt is missing or duplicated")
    name, original = matches[0]
    (OUTPUT / "OriginalInverseReferenceResults.json").write_bytes(original)
    return original, {"artifact": metadata, "archiveBytes": len(data),
        "archiveSHA256": transport.checksum(data), "wholeArchiveBytesVerified": True,
        "originalMembers": members, "selectedOriginal": {"path": name, "bytes": len(original),
                                                        "SHA256": RAW_SHA}}


def validate_existing_replies(raw, inverse_entry):
    record = load_json(raw)
    require(record["sourceCommit"] == SOURCE and record["sourceFingerprint"] == FINGERPRINT
            and record["sourceFingerprintAfter"] == FINGERPRINT and not record["verificationIssues"]
            and record["caseCount"] == 32 and record["cliPassed"] == record["mcpPassed"] == 31
            and record["passed"] is False, "The retained original refusal failure changed")
    require(record["binarySHA256"] == inverse_entry["binarySHA256"]
            and record["adjacentResourceSHA256"] == inverse_entry["adjacentResourceSHA256"],
            "Original helper/resource fingerprints differ")
    fixture_path = "Docs/ValidationCases/ComplexMatrixInverse.json"
    checker_path = "script/test_complex_matrix_inverse_reference.py"
    require(record["fixtureSHA256"] == transport.checksum(original_bytes(fixture_path))
            and record["scriptSHA256"] == transport.checksum(original_bytes(checker_path)),
            "Original receipt was not produced by the frozen original checker")
    previous = load_json(original_bytes(fixture_path))["cases"]
    current = load_json((ROOT / fixture_path).read_bytes())["cases"]
    inverse.preflight(previous)
    inverse.preflight(current)
    require([item["id"] for item in previous] == [item["id"] for item in current]
            and len(record["results"]) == 32, "Original case IDs/order changed")
    changes = []
    for before, after in zip(previous, current):
        if before != after:
            require(before["id"] == TRANSITION_ID and
                    {k: v for k, v in before.items() if k not in ("expected", "reference")} ==
                    {k: v for k, v in after.items() if k not in ("expected", "reference")},
                    "A case changed beyond the declared exact-spectrum upgrade")
            changes.append(before["id"])
    require(changes == [TRANSITION_ID], "The single explicit capability upgrade is missing")
    cli, a = inverse.decode_preserving_zero(record["transcripts"]["CLI"], "CLI")
    mcp, b = inverse.decode_preserving_zero(record["transcripts"]["MCP"], "MCP")
    require(not a and not b and len(cli) == 32 and len(mcp) == 33,
            "Original protocols contain incomplete or unsuccessful exchanges")
    by_id = {reply["id"]: reply for reply in mcp}
    require(len(by_id) == 33 and by_id["initialize"]["result"]["protocolVersion"] == inverse.PROTOCOL
            and by_id["initialize"]["result"]["serverInfo"]["version"] == record["version"]["version"],
            "Original MCP identity or reply multiplicity differs")
    observations, before_passed, after_passed = [], {"CLI": 0, "MCP": 0}, {"CLI": 0, "MCP": 0}
    transition_output = None
    for before, after, cli_reply, saved in zip(previous, current, cli, record["results"]):
        require(all(saved[key] == value for key, value in before.items()), "Saved original case differs")
        mcp_reply = by_id[before["id"]]
        require(saved["CLI"]["reply"] == cli_reply and saved["MCP"]["reply"] == mcp_reply,
                "Original transcript and recorded reply differ")
        left, left_error, left_issues = inverse.unpack_cli(cli_reply)
        right, right_error, right_issues = inverse.unpack_tool(mcp_reply, False)
        require(not left_issues and not right_issues and left == right and left_error == right_error,
                "Original protocol decoding or route agreement differs")
        entry = {"id": before["id"]}
        for label, output, error in (("CLI", left, left_error), ("MCP", right, right_error)):
            old_issues = inverse.verify(before, output, error)
            new_issues = inverse.verify(after, output, error)
            require(saved[label]["passed"] is (not old_issues) and saved[label]["issues"] == old_issues,
                    "Original pass/failure cannot be reproduced from its own reply")
            before_passed[label] += not old_issues
            after_passed[label] += not new_issues
            entry[label] = {"originalIssues": old_issues, "upgradedIssues": new_issues}
        observations.append(entry)
        if before["id"] == TRANSITION_ID:
            transition_output = copy.deepcopy(left)
    require(before_passed == {"CLI": 31, "MCP": 31}, "Original 31/32 refusal failure was lost")
    require(after_passed == {"CLI": 32, "MCP": 32}, "An existing reply fails the strict upgraded assertion")
    upgraded = next(item for item in current if item["id"] == TRANSITION_ID)
    require(upgraded["expected"] == {"kind": "eigenvalues", "exact": False, "maximumULPs": 0,
                                     "values": [["0", "1"], ["1", "0"]]},
            "Diagonal order, component values, multiplicity or zero-ULP requirement changed")
    controls = []
    variants = []
    wrong = copy.deepcopy(transition_output)
    wrong["value"]["list"]["_0"][0] = {"complex": {"_0": {"real": 0, "imaginary": 2}}}
    variants.append(("incorrect-imaginary-component", wrong, None))
    wrong = copy.deepcopy(transition_output)
    wrong["value"]["list"]["_0"].pop()
    variants.append(("missing-algebraic-multiplicity", wrong, None))
    wrong = copy.deepcopy(transition_output)
    wrong["value"]["list"]["_0"].reverse()
    variants.append(("incorrect-retained-diagonal-order", wrong, None))
    wrong = copy.deepcopy(transition_output)
    wrong["exact"] = True
    variants.append(("false-exactness", wrong, None))
    variants.append(("historical-unsupported-is-no-longer-accepted", None,
                     {"code": "unsupported_operation", "message": "Synthetic rejection control"}))
    wrong = copy.deepcopy(transition_output)
    wrong["value"]["list"]["_0"][0] = {"real": {"_0": 0.0}}
    variants.append(("lost-imaginary-component", wrong, None))
    for name, output, error in variants:
        issues = inverse.verify(upgraded, output, error)
        require(issues, "Corrupted-reply control unexpectedly passed: " + name)
        controls.append({"name": name, "rejected": True, "issues": issues,
                         "productExecution": False})
    return {"caseCount": 32, "originalPassed": before_passed, "upgradedPassed": after_passed,
            "changedCaseIDs": changes, "observations": observations,
            "negativeCheckerControls": controls, "binarySHA256": record["binarySHA256"],
            "adjacentResourceSHA256": record["adjacentResourceSHA256"],
            "interpretation": "Revalidation of the original 209ffea replies, with no new product execution."}


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    report = {"schemaVersion": 1, "readerCommit": os.environ.get("GITHUB_SHA"),
        "sourceRun": RUN, "sourceJob": JOB, "sourceCommit": SOURCE, "sourceFingerprint": FINGERPRINT,
        "productExecution": False, "swiftExecution": False, "nativeExecution": False,
        "fullFeatureAcceptance": False, "verificationIssues": [], "passed": False}
    original = None
    try:
        report["sourceIdentity"] = validate_source()
        report["retainedRun"], inverse_entry = validate_retained_eigen_run()
        original, report["originalArchive"] = read_original()
        report["originalReplies"] = validate_existing_replies(original, inverse_entry)
        report["passed"] = True
    except Exception as error:
        report["verificationIssues"].append(type(error).__name__ + ": " + str(error))
        traceback.print_exc()
    data = (json.dumps(report, indent=2, ensure_ascii=False) + "\n").encode()
    (OUTPUT / "Readback.json").write_bytes(data)
    transport.emit("AXIOM_EIGEN_READBACK_SUMMARY", {
        "readerCommit": report["readerCommit"], "sourceCommit": SOURCE,
        "passed": report["passed"], "verificationIssues": report["verificationIssues"],
        "productExecution": False,
        "originalPassed": report.get("originalReplies", {}).get("originalPassed"),
        "upgradedPassed": report.get("originalReplies", {}).get("upgradedPassed")})
    if original is not None:
        transport.export_bytes({"artifact": ARTIFACT["name"], "path": "OriginalInverseReferenceResults.json",
            "bytes": len(original), "SHA256": transport.checksum(original)}, original)
    transport.export_bytes({"artifact": "ComplexMatrixEigen-readback", "path": "Readback.json",
        "bytes": len(data), "SHA256": transport.checksum(data)}, data)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
