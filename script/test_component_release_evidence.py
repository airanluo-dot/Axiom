#!/usr/bin/env python3
"""Recheck saved Release evidence and reject corrupted XML; never run helpers."""
from __future__ import annotations

import copy
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile

from collect_component_release_evidence import check_xctest, SUITES
from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
import test_list_control_reference as list_reference
import test_conditional_component_shapes as shape_reference
from version import ROOT

SAVED = ROOT / "Docs/Evidence/ComponentReleaseOptimizer-After"
OUTPUT = ROOT / "artifacts/component-release-evidence/Results.json"


def sha256(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def main() -> int:
    report = {
        "schemaVersion": 1,
        "mode": "saved-original-evidence-verification",
        "productTestsRerun": False,
        "helperExecutions": 0,
        "swiftWasRun": False,
        "nativeExecuted": False,
        "controls": [],
        "references": {},
        "issues": [],
    }
    try:
        source = git_metadata("rev-parse", "HEAD")
        require(bool(source), "Missing verification checkout identity")
        if os.environ.get("GITHUB_ACTIONS") == "true" or os.environ.get("GITHUB_SHA"):
            require(source == os.environ.get("GITHUB_SHA"), "Verification checkout differs from its trigger")
        report.update(verificationSourceCommit=source, verificationSourceFingerprint=source_fingerprint())
        record = json.loads((SAVED / "Readback.json").read_text())
        identity = json.loads((SAVED / "SourceIdentity.json").read_text())
        report["originalProductSourceCommit"] = identity["sourceCommit"]
        report["originalProductFingerprint"] = identity["sourceFingerprint"]
        report["originalJobConclusion"] = record["originalRun"]["conclusion"]
        require(identity["sourceCommit"] == record["sourceCommit"] == "a77a6cb92fda44ef5cf4b080af5f65e0db201ff3",
                "Unexpected original product source")
        # New test methods in the current checkout must not be mistaken
        # for methods in the original 61-case XML. Check both recorded
        # digests of the original declarations before deriving identities.
        original_tests = SAVED / "OriginalTests"
        for path, metadata in identity["retainedInputs"].items():
            selected = original_tests / (Path(path).name + ".txt") if path.startswith("Tests/") else ROOT / path
            require(selected.resolve().is_relative_to(ROOT.resolve()) and not selected.is_symlink()
                    and git_metadata("hash-object", "--", str(selected)) == metadata["gitBlob"]
                    and sha256(selected.read_bytes()) == metadata["sha256"],
                    "The original test, fixture or checker changed: " + path)

        archive_bytes = (SAVED / "Evidence.zip").read_bytes()
        archive_metadata = json.loads((SAVED / "Archive.json").read_text())
        require(len(archive_bytes) == archive_metadata["bytes"] and sha256(archive_bytes) == archive_metadata["sha256"],
                "The original inner archive changed")
        with zipfile.ZipFile(SAVED / "Evidence.zip") as archive:
            names = archive.namelist()
            expected_names = [member["path"] for member in archive_metadata["members"]]
            require(len(names) == len(set(names)) == len(expected_names) == len(set(expected_names)) == 18
                    and set(names) == set(expected_names), "Missing or duplicate archive member")
            members = {}
            for member in archive_metadata["members"]:
                raw = archive.read(member["path"])
                require(len(raw) == member["bytes"] and sha256(raw) == member["sha256"],
                        "Original archive member changed: " + member["path"])
                members[member["path"]] = raw
        require((SAVED / "SourceIdentity.json").read_bytes() == members["SourceIdentity.json"],
                "Original source identity bytes changed")
        original_result = json.loads(members["Results.json"])
        require(original_result["sourceIdentity"] == identity
                and original_result["sourceFingerprint"] == identity["sourceFingerprint"],
                "Original source identity records differ")
        require((SAVED / "Results.json").read_bytes() == members["Results.json"], "Original failed aggregate report changed")
        require(original_result["passed"] is False and original_result["issues"] == [
            "Original selected XCTest identities changed",
            "Actual XCTest identities differ from all 61 original methods",
        ], "The original aggregate failure must remain explicit")
        report["originalAggregateIssues"] = original_result["issues"]

        xml_path = SAVED / "Tests.xml"
        xml_bytes = xml_path.read_bytes()
        require(xml_bytes == members["Tests.xml"] and sha256(xml_bytes) == record["xctest"]["sha256"],
                "The original XCTest bytes changed")
        summary, issues = check_xctest(xml_path, original_tests=original_tests)
        require(not issues, "Original XML failed the corrected gate: " + repr(issues))
        identities = {tuple(item) for item in summary["identities"]}
        require(("ComponentCancellationTests", "testActualCancellationBetweenComponentSamplesIsNotADomainHole") in identities,
                "Same-line class annotation lost the real cancellation method")
        require(("LazyListControlTests", "testCancellationDuringADemandedCallbackDoesNotReturnPartialResults") in identities,
                "Same-line method annotation lost the real cancellation method")
        report["originalXCTest"] = summary
        report["annotationDeclarationsVerified"] = True
        root = ET.fromstring(xml_bytes)
        variants = ["missing-case", "duplicate-case", "unknown-name", "foreign-class",
                    "skipped", "failure", "error", "missing-time", "nan-time", "infinite-time",
                    "negative-time", "zero-cases", "malformed-xml", "missing-file"]
        with tempfile.TemporaryDirectory(prefix="axiom-component-xml-") as directory:
            for variant in variants:
                path = Path(directory) / (variant + ".xml")
                tree = copy.deepcopy(root)
                cases = list(tree.iter("testcase"))
                first = cases[0]
                parents = {child: parent for parent in tree.iter() for child in parent}
                if variant == "missing-case":
                    parents[first].remove(first)
                elif variant == "duplicate-case":
                    parents[first].append(copy.deepcopy(first))
                elif variant == "unknown-name":
                    first.set("name", "testUnselectedInventedIdentity")
                elif variant == "foreign-class":
                    first.set("classname", "AxiomDocumentTests.CollectionShapeTests")
                elif variant in ("skipped", "failure", "error"):
                    ET.SubElement(first, variant)
                elif variant == "missing-time":
                    first.attrib.pop("time")
                elif variant in ("nan-time", "infinite-time", "negative-time"):
                    first.set("time", {"nan-time": "nan", "infinite-time": "inf", "negative-time": "-1"}[variant])
                elif variant == "zero-cases":
                    for case in cases:
                        parents[case].remove(case)
                if variant == "malformed-xml":
                    path.write_bytes(b"<testsuite><testcase")
                elif variant != "missing-file":
                    path.write_bytes(ET.tostring(tree, encoding="utf-8"))
                try:
                    _, failures = check_xctest(path, original_tests=original_tests)
                    rejected = bool(failures)
                except (OSError, ET.ParseError, KeyError, ValueError) as error:
                    rejected = True
                    failures = [type(error).__name__ + ": " + str(error)]
                require(rejected, "Corrupt XML was accepted: " + variant)
                report["controls"].append({"id": variant, "rejected": True, "issues": failures})

        binaries = original_result["buildProvenance"]["binarySHA256"]
        for name, (fixture_path, count) in SUITES.items():
            receipt = json.loads(members[name + ".json"])
            fixture = json.loads((ROOT / fixture_path).read_text())
            checker = list_reference if name == "ListControl" else shape_reference
            require(receipt["passed"] is True and receipt["baselineOnly"] is False
                    and receipt["verificationIssues"] == [] and receipt["failedCases"] == [],
                    "A saved interface check did not pass: " + name)
            require(receipt["sourceCommit"] == identity["sourceCommit"]
                    and receipt["sourceFingerprint"] == receipt["sourceFingerprintAfter"] == identity["sourceFingerprint"]
                    and receipt["binarySHA256"] == receipt["binarySHA256After"] == binaries,
                    "Saved source/helper identity differs: " + name)
            require(receipt["fixtureSHA256"] == sha256((ROOT / fixture_path).read_bytes())
                    and receipt["caseCount"] == len(receipt["results"]) == len(fixture["cases"]) == count,
                    "Original fixed interface cases changed: " + name)
            for case, saved in zip(fixture["cases"], receipt["results"]):
                require(saved["id"] == case["id"] and saved["request"] == case["request"]
                        and saved["expected"] == case["expected"], "Original case input/expectation changed")
                for protocol in ("cli", "mcp"):
                    unpack = checker.unpack_cli if protocol == "cli" else checker.unpack_mcp
                    value, error, envelope_issues = unpack(saved[protocol])
                    problems = envelope_issues + checker.check(case, value, error)
                    require(not problems, name + "/" + case["id"] + "/" + protocol + ": " + repr(problems))
            report["references"][name] = {"casesPerInterfaceRechecked": count, "helpersRerun": False,
                                         "originalReceiptSHA256": sha256(members[name + ".json"])}
        report["originalInnerArchiveSHA256"] = sha256(archive_bytes)
        report["originalMembersVerified"] = len(members)
    except Exception as error:
        report["issues"].append(type(error).__name__ + ": " + str(error))
    report["passed"] = not report["issues"]
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2), flush=True)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
