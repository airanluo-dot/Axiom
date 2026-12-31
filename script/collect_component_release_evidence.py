#!/usr/bin/env python3
"""Preserve and check existing component tests against actual Release helpers."""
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

OUT = ROOT / "artifacts/component-release"
TEST_FILES = [
    "Tests/AxiomMathTests/ComponentEvaluationTests.swift",
    "Tests/AxiomMathTests/ConditionalComponentShapeTests.swift",
    "Tests/AxiomMathTests/NestedConditionalComponentShapeTests.swift",
    "Tests/AxiomMathTests/LazyListComponentTests.swift",
    "Tests/AxiomMathTests/LazyListControlTests.swift",
    "Tests/AxiomMathTests/CollectionShapeTests.swift",
]
SUITES = {
    "ListControl": ("Docs/ValidationCases/ListControl.json", 32),
    "ConditionalShapes": ("Docs/ValidationCases/ConditionalComponentShapes.json", 7),
    "NestedShapes": ("Docs/ValidationCases/NestedControlShapes.json", 6),
    "CollectionShapes": ("Docs/ValidationCases/CollectionControlShapes.json", 19),
}


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_xctest(xml_path: Path, *, original_tests: Path | None = None) -> tuple[dict, list[str]]:
    """Check the real selected identities, including same-line Swift attributes."""
    issues: list[str] = []

    def require(condition: bool, message: str) -> None:
        if not condition:
            issues.append(message)

    expected = set()
    for path in TEST_FILES:
        current_class = None
        inputs = (ROOT / path if original_tests is None else original_tests / (Path(path).name + ".txt"))
        for line in inputs.read_text().splitlines():
            declaration = re.search(r"\bclass\s+(\w+)\s*:\s*XCTestCase", line)
            method = re.search(r"\bfunc\s+(test\w+)\(", line)
            if declaration:
                current_class = declaration.group(1)
            elif method:
                if current_class is None:
                    raise ValueError("Method has no XCTest class in " + path)
                expected.add((current_class, method.group(1)))
    require(len(expected) == 61, "Original selected XCTest identities changed")
    root = ET.fromstring(xml_path.read_bytes())
    cases = list(root.iter("testcase"))
    observed = []
    for case in cases:
        classname, method = case.get("classname", ""), case.get("name", "")
        if classname.startswith("AxiomMathTests."):
            classname = classname[len("AxiomMathTests."):]
        if method.endswith("()"):
            method = method[:-2]
        observed.append((classname, method))
        require(not any(case.findall(tag) for tag in ["failure", "error", "skipped"]),
                "XCTest failed, errored or skipped: " + classname + "/" + method)
        try:
            elapsed = float(case.attrib["time"])
            require(math.isfinite(elapsed) and elapsed >= 0, "XCTest has invalid time")
        except (KeyError, ValueError):
            issues.append("XCTest is missing a numeric time")
    require(len(observed) == 61 and len(set(observed)) == 61 and set(observed) == expected,
            "Actual XCTest identities differ from all 61 original methods")
    summary = {"file": xml_path.name, "sha256": digest(xml_path),
                        "executed": len(observed), "identities": [list(item) for item in observed]}

    return summary, issues


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    issues: list[str] = []
    report = {
        "schemaVersion": 1,
        "buildConfiguration": "release",
        "nativeExecuted": False,
        "scope": "Swift 6.2 Linux optimized helper builds and unchanged bounded component/list tests; no macOS, physical or full-release acceptance.",
        "issues": issues,
        "references": {},
    }

    def require(condition: bool, message: str) -> None:
        if not condition:
            issues.append(message)

    try:
        source = git_metadata("rev-parse", "HEAD")
        fingerprint = source_fingerprint()
        require(bool(source) and source == os.environ["GITHUB_SHA"], "Actual checkout identity differs")
        report.update(sourceCommit=source, sourceFingerprint=fingerprint,
                      worktreeChanges=git_metadata("status", "--porcelain").splitlines())
        require(not report["worktreeChanges"], "Tracked or unignored worktree changes remain")
        for name in ["IDENTITY", "DEPENDENCIES", "CLI", "MCP", "PROVENANCE", "TESTS",
                     "LIST", "CONDITIONAL", "NESTED", "COLLECTION"]:
            outcome = os.environ.get("COMPONENT_RELEASE_" + name)
            require(outcome == "success", name + " step did not succeed: " + str(outcome))
        identity = json.loads((OUT / "SourceIdentity.json").read_text())
        provenance = json.loads((OUT / "BuildProvenance.json").read_text())
        report["sourceIdentity"] = identity
        report["buildProvenance"] = provenance
        require(identity["sourceCommit"] == source == provenance["sourceCommit"], "Build/source commits differ")
        require(identity["sourceFingerprint"] == fingerprint == provenance["sourceFingerprint"], "Build/source fingerprints differ")
        binary_dir = (ROOT / ".build/release").resolve()
        binary_hashes = {name: digest(binary_dir / name) for name in ["axiom", "axiom-mcp"]}
        require(provenance["binarySHA256"] == binary_hashes, "Release helper bytes changed after building")
        require(Path(provenance["binaryDirectory"]) == binary_dir, "Build provenance is not the Release directory")

        summary, testcase_issues = check_xctest(OUT / "Tests.xml")
        report["xctest"] = summary
        issues.extend(testcase_issues)

        for name, (fixture_path, count) in SUITES.items():
            path = OUT / (name + ".json")
            data = json.loads(path.read_text())
            fixture = json.loads((ROOT / fixture_path).read_text())
            results = data.get("results", [])
            require(data.get("passed") is True and data.get("baselineOnly") is False, name + " did not pass in verification mode")
            require(data.get("verificationIssues") == [] and data.get("failedCases") == [], name + " reports failures")
            require(data.get("sourceCommit") == source and data.get("sourceFingerprint") == fingerprint
                    and data.get("sourceFingerprintAfter") == fingerprint, name + " source identity differs")
            require(Path(data["binaryDirectory"]) == binary_dir and data["binarySHA256"] == binary_hashes
                    and data["binarySHA256After"] == binary_hashes, name + " did not retain the actual Release helpers")
            require(data.get("fixtureSHA256") == digest(ROOT / fixture_path), name + " fixture hash differs")
            require(data.get("caseCount") == count and len(results) == count
                    and [row.get("id") for row in results] == [row["id"] for row in fixture["cases"]],
                    name + " original case identities differ")
            require(all(row.get("cliPassed") is True and row.get("mcpPassed") is True
                        and row.get("cliIssues") == [] and row.get("mcpIssues") == [] for row in results),
                    name + " contains a failing original assertion")
            report["references"][name] = {"cases": len(results),
                "cliPassed": sum(row.get("cliPassed") is True for row in results),
                "mcpPassed": sum(row.get("mcpPassed") is True for row in results),
                "sha256": digest(path), "fixtureSHA256": digest(ROOT / fixture_path)}
    except Exception as error:
        issues.append(type(error).__name__ + ": " + str(error))

    report["passed"] = not issues
    (OUT / "Results.json").write_text(json.dumps(report, indent=2) + "\n")
    raw_paths = sorted(path for path in OUT.iterdir() if path.is_file() and path.name not in ["Evidence.zip", "Archive.json"])
    archive = OUT / "Evidence.zip"
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for path in raw_paths:
            output.write(path, arcname=path.name)
    (OUT / "Archive.json").write_text(json.dumps({
        "sha256": digest(archive), "bytes": archive.stat().st_size,
        "members": [{"path": path.name, "bytes": path.stat().st_size, "sha256": digest(path)} for path in raw_paths],
    }, indent=2) + "\n")
    # Carry exact originals in the job log as well as the artifact, with bounded log size.
    exported = ["SourceIdentity.json", "BuildProvenance.json", "Tests.xml", "Results.json", "Archive.json"]
    if archive.stat().st_size <= 2_000_000:
        exported.append("Evidence.zip")
    else:
        print("COMPONENT_RELEASE_ARCHIVE_ARTIFACT_ONLY " + str(archive.stat().st_size), flush=True)
    for name in exported:
        path = OUT / name
        if not path.exists():
            print("COMPONENT_RELEASE_MISSING " + name, flush=True)
            continue
        raw = path.read_bytes()
        encoded = base64.b64encode(raw).decode("ascii")
        print("COMPONENT_RELEASE_BEGIN " + json.dumps({"path": name, "bytes": len(raw),
              "sha256": hashlib.sha256(raw).hexdigest(), "base64Bytes": len(encoded)}), flush=True)
        for offset in range(0, len(encoded), 12000):
            print("COMPONENT_RELEASE_CHUNK " + json.dumps({"path": name, "offset": offset,
                  "data": encoded[offset:offset + 12000]}), flush=True)
        print("COMPONENT_RELEASE_END " + name, flush=True)
    print(json.dumps({"passed": report["passed"], "issues": issues,
                      "xctest": report.get("xctest", {}).get("executed"), "references": report["references"]}), flush=True)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--check-xunit":
        try:
            summary, problems = check_xctest(Path(sys.argv[2]))
            print(json.dumps({"mode": "saved-xunit-verification", "xctest": summary, "issues": problems,
                              "passed": not problems, "productTestsRerun": False}), flush=True)
            sys.exit(1 if problems else 0)
        except (OSError, ET.ParseError, KeyError, ValueError) as error:
            print(json.dumps({"mode": "saved-xunit-verification", "passed": False,
                              "issues": [type(error).__name__ + ": " + str(error)]}), flush=True)
            sys.exit(1)
    if len(sys.argv) != 1:
        raise SystemExit("Usage: collect_component_release_evidence.py [--check-xunit PATH]")
    sys.exit(main())
