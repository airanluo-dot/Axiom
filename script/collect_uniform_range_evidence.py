#!/usr/bin/env python3
"""Preserve source-bound Uniform distribution range evidence without masking failed checks."""
from __future__ import annotations

import base64
import hashlib
import json
import math
import os
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUT = ROOT / "artifacts/uniform-range"
TEST_FILES = [
    "Tests/AxiomNumericsTests/UniformDistributionRangeTests.swift",
    "Tests/AxiomNumericsTests/DistributionMomentScalingTests.swift",
    "Tests/AxiomNumericsTests/DistributionDensityScalingTests.swift",
    "Tests/AxiomNumericsTests/StudentIntervalProbabilityTests.swift",
    "Tests/AxiomNumericsTests/DistributionTailTests.swift",
]


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def xctest_record(path: Path) -> tuple[dict, list[str]]:
    expected = set()
    for source in TEST_FILES:
        current_class = None
        for line in (ROOT / source).read_text().splitlines():
            declaration = re.search(r"\bclass\s+(\w+)\s*:\s*XCTestCase", line)
            if declaration:
                current_class = declaration.group(1)
            method = re.search(r"\bfunc\s+(test\w+)\(", line)
            if method:
                if current_class is None:
                    raise ValueError("Missing XCTest class: " + source)
                identity = (current_class, method.group(1))
                if identity in expected:
                    raise ValueError("Duplicate declared test identity")
                expected.add(identity)
    if len(expected) != 32:
        raise ValueError("The original 8 new and 24 retained XCTest identities changed")
    cases = list(ET.fromstring(path.read_bytes()).iter("testcase"))
    observed, issues, failures = [], [], []
    for case in cases:
        classname = case.attrib.get("classname", "").split(".")[-1]
        method = case.attrib.get("name", "")
        if method.endswith("()"):
            method = method[:-2]
        identity = (classname, method)
        observed.append(identity)
        tags = {tag: len(case.findall(tag)) for tag in ("failure", "error", "skipped")}
        if any(tags.values()):
            failures.append({"class": classname, "method": method, "elements": tags,
                             "xml": ET.tostring(case, encoding="unicode")})
        try:
            duration = float(case.attrib["time"])
            if not math.isfinite(duration) or duration < 0:
                raise ValueError()
        except (KeyError, ValueError):
            issues.append("Missing or invalid testcase duration: " + str(identity))
    if len(observed) != 32 or len(set(observed)) != 32 or set(observed) != expected:
        issues.append("Actual XCTest identities differ from all 32 original methods")
    return {"path": path.name, "sha256": digest(path), "executed": len(observed),
            "unique": len(set(observed)), "passed": len(cases) - len(failures),
            "failures": failures, "identities": [list(value) for value in observed]}, issues


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    issues = []
    report = {"schemaVersion": 1, "phase": os.environ.get("AXIOM_UNIFORM_RANGE_PHASE"),
              "nativeExecuted": False, "issues": issues, "references": {},
              "scope": "Fixed Uniform distribution range and retained tail/inference checks on Linux. No native, physical or complete-release acceptance."}

    def require(condition, message):
        if not condition:
            issues.append(message)

    try:
        source = git_metadata("rev-parse", "HEAD")
        fingerprint = source_fingerprint()
        require(bool(source) and source == os.environ["GITHUB_SHA"], "Actual checkout identity differs")
        report.update(sourceCommit=source, sourceFingerprint=fingerprint,
                      worktreeChanges=git_metadata("status", "--porcelain").splitlines())
        require(not report["worktreeChanges"], "Tracked or unignored worktree changes remain")
        identity = json.loads((OUT / "SourceIdentity.json").read_text())
        report["sourceIdentity"] = identity
        require(identity["sourceCommit"] == source and identity["sourceFingerprint"] == fingerprint,
                "Source identity changed between building and collection")
        report["stepOutcomes"] = {name: os.environ.get("UNIFORM_RANGE_" + name)
                                 for name in ("IDENTITY", "DEPENDENCIES", "HELPERS", "TESTS",
                                              "REFERENCE", "STUDENT")}
        for name in ("IDENTITY", "DEPENDENCIES", "HELPERS"):
            require(report["stepOutcomes"][name] == "success", name + " did not complete successfully")
        binary = (ROOT / ".build/debug").resolve()
        hashes = {name: digest(binary / name) for name in ("axiom", "axiom-mcp")}
        report["binaryDirectory"] = str(binary)
        report["binarySHA256"] = hashes

        tests, test_issues = xctest_record(OUT / "Tests.xml")
        report["xctest"] = tests
        issues.extend(test_issues)
        if tests["failures"]:
            issues.append("Original XCTest assertions failed, errored or were skipped")

        result = json.loads((OUT / "ReferenceResults.json").read_text())
        require(result.get("sourceCommit") == source and
                result.get("sourceFingerprint") == result.get("sourceFingerprintAfter") == fingerprint,
                "Uniform range source identities differ")
        require(result.get("binarySHA256") == hashes and Path(result["binaryDirectory"]) == binary,
                "Uniform range helper identity differs")
        require(result.get("fixtureSHA256") == digest(ROOT / "Docs/ValidationCases/UniformDistributionRange.json"),
                "Uniform range fixed inputs changed")
        require(result.get("caseCount") == 111 and len(result.get("results", {})) == 111,
                "The fixed 48 inputs / 111 requests changed")
        require(result.get("verificationIssues") == [], "Uniform range verification has infrastructure issues")
        report["references"]["UniformRange"] = {"sha256": digest(OUT / "ReferenceResults.json"),
            "cases": result.get("caseCount"), "protocols": result.get("protocols"),
            "passed": result.get("passed"), "verificationIssues": result.get("verificationIssues")}
        for protocol in ("CLI", "MCP"):
            state = result.get("protocols", {}).get(protocol, {})
            require(state.get("status") == "complete" and state.get("executedCases") == 111
                    and state.get("checkedCases") == 111, protocol + " batch was incomplete")
            require(state.get("passedCases") == 111, protocol + " original interval assertions failed")
        require(result.get("passed") is True, "Uniform range reference did not pass")

        path = OUT / "StudentResults.json"
        original = json.loads(path.read_text())
        require(original.get("sourceCommit") == source and original.get("sourceFingerprint") == fingerprint,
                "Student interval source identity differs")
        require(original.get("binarySHA256") == hashes, "Student interval helper identity differs")
        require(original.get("fixtureSHA256") == digest(ROOT / "Docs/ValidationCases/StudentIntervalProbability.json"),
                "Student interval fixed fixture changed")
        require(original.get("caseCount") == 78 and len(original.get("results", {})) == 78,
                "Student interval original count differs")
        require(original.get("passed") is True and original.get("verificationIssues") == [],
                "Student interval controls did not pass")
        for protocol in ("CLI", "MCP"):
            state = original.get("protocols", {}).get(protocol, {})
            require(state.get("status") == "complete" and state.get("executedCases") == 78
                    and state.get("checkedCases") == 78 and state.get("passedCases") == 78,
                    protocol + " Student interval original assertions did not pass")
        report["references"]["StudentInterval"] = {"sha256": digest(path), "cases": 78,
            "protocols": original.get("protocols"), "passed": original.get("passed"),
            "verificationIssues": original.get("verificationIssues")}
        for name, outcome in report["stepOutcomes"].items():
            require(outcome == "success", name + " step did not succeed: " + str(outcome))
    except Exception as error:
        issues.append(type(error).__name__ + ": " + str(error))

    report["passed"] = not issues
    (OUT / "Results.json").write_text(json.dumps(report, indent=2) + "\n")
    paths = sorted(path for path in OUT.iterdir()
                   if path.is_file() and path.name not in ("Evidence.zip", "Archive.json"))
    archive = OUT / "Evidence.zip"
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for path in paths:
            output.write(path, arcname=path.name)
    (OUT / "Archive.json").write_text(json.dumps({
        "sha256": digest(archive), "bytes": archive.stat().st_size,
        "members": [{"path": path.name, "bytes": path.stat().st_size, "sha256": digest(path)} for path in paths]
    }, indent=2) + "\n")
    exported = ["SourceIdentity.json", "Tests.xml", "Results.json", "Archive.json"]
    if archive.stat().st_size <= 2_000_000:
        exported.append("Evidence.zip")
    else:
        print("UNIFORM_RANGE_ARCHIVE_ARTIFACT_ONLY " + str(archive.stat().st_size), flush=True)
    for name in exported:
        path = OUT / name
        if not path.exists():
            print("UNIFORM_RANGE_MISSING " + name, flush=True)
            continue
        raw = path.read_bytes()
        encoded = base64.b64encode(raw).decode("ascii")
        print("UNIFORM_RANGE_BEGIN " + json.dumps({"path": name, "bytes": len(raw),
              "sha256": hashlib.sha256(raw).hexdigest(), "base64Bytes": len(encoded)}), flush=True)
        for offset in range(0, len(encoded), 12000):
            print("UNIFORM_RANGE_CHUNK " + json.dumps({"path": name, "offset": offset,
                  "data": encoded[offset:offset + 12000]}), flush=True)
        print("UNIFORM_RANGE_END " + name, flush=True)
    print(json.dumps({"passed": report["passed"], "issues": issues,
                      "xctest": report.get("xctest", {}).get("executed"),
                      "references": report["references"]}), flush=True)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
