#!/usr/bin/env python3
"""Read-only SemVer release-history checks; this is not the full release gate."""
import argparse
from datetime import datetime
import json
from pathlib import Path
import re
import subprocess

from version import ROOT, validated_source

_TAG = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-beta\.([1-9][0-9]*))?")
_NOTE_BASE = re.compile(r"^<!-- axiom-previous-release: ([^\s]+) -->$", re.MULTILINE)


class ReleaseHistoryError(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise ReleaseHistoryError(message)


def parse_tag(tag):
    match = _TAG.fullmatch(tag) if isinstance(tag, str) else None
    require(match is not None, "Invalid canonical Axiom release tag: " + str(tag))
    return tuple(int(match[i]) for i in (1, 2, 3)), (int(match[4]) if match[4] else None)


def platform_tag(tag):
    if isinstance(tag, str) and tag.startswith("windows-v"):
        return "windows", *parse_tag(tag[len("windows-"):])
    return "macos", *parse_tag(tag)


def canonical_tag(value, *, platform="macos"):
    require(platform in ("macos", "windows"), "Unknown release platform")
    try:
        validated_source(value)
    except ValueError as error:
        raise ReleaseHistoryError(str(error)) from error
    pre = value["prerelease"]
    core = ".".join(str(value[k]) for k in ("major", "minor", "patch"))
    return ("windows-v" if platform == "windows" else "v") + core + ("-beta." + pre[1] if pre else "")


def decode_pages(text):
    """GitHub CLI --paginate emits consecutive JSON arrays, one per page."""
    pages = []
    decoder = json.JSONDecoder()
    position = 0
    while position < len(text):
        if text[position].isspace():
            position += 1
            continue
        try:
            page, position = decoder.raw_decode(text, position)
        except ValueError as error:
            raise ReleaseHistoryError("Incomplete or malformed release page") from error
        require(isinstance(page, list) and all(isinstance(item, dict) for item in page),
                "A release page must be an array of objects")
        pages.append(page)
    require(bool(pages), "GitHub returned no release page")
    return pages


def capture_pages(repository, output):
    require(re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository) is not None,
            "Expected an owner and repository")
    # Never consume a truncated stream from a failed pagination request.
    result = subprocess.run(["gh", "api", "--paginate", f"repos/{repository}/releases?per_page=100"],
                            cwd=ROOT, text=True, stdout=subprocess.PIPE)
    require(result.returncode == 0, "Reading the complete release history failed")
    pages = decode_pages(result.stdout)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(pages, ensure_ascii=False, indent=2) + "\n")


def release_records(pages):
    require(isinstance(pages, list), "Release API snapshot must be an array")
    if all(isinstance(page, list) for page in pages):
        pages = [item for page in pages for item in page]
    require(all(isinstance(item, dict) for item in pages), "Invalid paginated release snapshot")
    return pages


def published_time(value):
    require(isinstance(value, str), "Published release has no publication time")
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as error:
        raise ReleaseHistoryError("Invalid publication time") from error
    require(result.tzinfo is not None and result.utcoffset() is not None,
            "Publication time must include its timezone")
    return result


def validate_history(candidate, tags, pages, source_versions, *, platform="macos"):
    """Validate actual published versions, while treating existing tags as immutable."""
    target = canonical_tag(candidate, platform=platform)
    _, target_core, target_beta = platform_tag(target)
    require(isinstance(tags, (list, tuple, set)) and all(isinstance(t, str) for t in tags),
            "Invalid Git tag snapshot")
    records = release_records(pages)
    require(target not in tags and not any(r.get("tag_name") == target for r in records),
            "Target tag or release already exists; it cannot be reused")
    published = []
    seen = set()
    for release in records:
        require(type(release.get("draft")) is bool and type(release.get("prerelease")) is bool,
                "Release flags must be explicit booleans")
        if release["draft"]:
            continue
        tag = release.get("tag_name")
        release_platform, core, beta = platform_tag(tag)
        require(tag not in seen, "Duplicate published tag in release snapshot: " + tag)
        seen.add(tag)
        require(release["prerelease"] == (beta is not None), "Release channel disagrees with its tag: " + tag)
        require(tag in tags, "Published release has no corresponding Git tag: " + tag)
        require(tag in source_versions, "Missing canonical Version.json at published tag: " + tag)
        old_version = source_versions[tag]
        require(canonical_tag(old_version, platform=release_platform) == tag, "Published tag disagrees with its source version: " + tag)
        published.append({"tag": tag, "platform": release_platform, "core": core, "beta": beta,
                          "build": old_version["build"], "published": published_time(release.get("published_at"))})
    maximum_build = max((r["build"] for r in published), default=0)
    require(candidate["build"] > maximum_build, "Build number must exceed every previously published build")
    # Both platforms share one increasing build counter. Compare Betas and
    # notes within a platform so the first Windows build leaves Mac tags intact.
    for_platform = [r for r in published if r["platform"] == platform]
    same_core = [r for r in for_platform if r["core"] == target_core]
    if target_beta is not None:
        require(not any(r["beta"] is None for r in same_core), "A Beta cannot follow its version's Stable release")
        numbers = sorted(r["beta"] for r in same_core if r["beta"] is not None)
        require(numbers == list(range(1, len(numbers) + 1)), "Existing same-version Beta history is not contiguous")
        require(target_beta == len(numbers) + 1, "Beta sequence must advance by one; a new version starts at Beta 1")
    same_channel = [r for r in for_platform if (r["beta"] is not None) == (target_beta is not None)]
    previous = max(same_channel, key=lambda r: (r["published"], r["core"], r["beta"] or 0))["tag"] if same_channel else None
    return {
        "schemaVersion": 1, "target": target, "build": candidate["build"],
        "channel": "beta" if target_beta is not None else "stable",
        "publishedReleaseCount": len(published), "maximumPublishedBuild": maximum_build,
        "previousReleaseInSameChannel": previous,
        "notesComparisonBase": previous or "initial",
        "historyChecksPassed": True, "fullReleaseGatePassed": False,
        "scope": "Version history and immutable target checks only; no native, physical, artifact or publication acceptance.",
    }


def validate_notes(notes, history):
    markers = _NOTE_BASE.findall(notes)
    require(markers == [history["notesComparisonBase"]],
            "Release notes must declare exactly the actual same-channel comparison base: "
            + history["notesComparisonBase"])
    return history["notesComparisonBase"]


def git_output(root, *arguments):
    result = subprocess.run(["git", "-c", "safe.directory=" + str(root), *arguments],
                            cwd=root, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    require(result.returncode == 0, "Cannot read immutable repository history: " + " ".join(arguments))
    return result.stdout


def inspect_repository_history(releases_path, *, root=ROOT, candidate=None, platform="macos"):
    """Read tag versions through Git, never infer old builds from tag text."""
    root = Path(root).resolve()
    candidate = json.loads((root/"Sources/AxiomVersion/Resources/Version.json").read_text()) if candidate is None else candidate
    records = release_records(json.loads(Path(releases_path).read_text()))
    tags = git_output(root, "tag", "--list").splitlines()
    source_versions = {}
    for item in records:
        require(type(item.get("draft")) is bool, "Release draft flag is missing")
        if item["draft"]:
            continue
        tag = item.get("tag_name")
        platform_tag(tag)
        if tag not in tags:
            continue
        data = git_output(root, "show", "refs/tags/" + tag + ":Sources/AxiomVersion/Resources/Version.json")
        try:
            source_versions[tag] = json.loads(data)
        except ValueError as error:
            raise ReleaseHistoryError("Invalid canonical version at " + tag) from error
    report = validate_history(candidate, tags, records, source_versions, platform=platform)
    report["sourceCommit"] = git_output(root, "rev-parse", "HEAD").strip()
    report["releaseSnapshot"] = str(Path(releases_path).resolve())
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--releases", required=True, type=Path)
    parser.add_argument("--platform", choices=("macos", "windows"), default="macos")
    parser.add_argument("--capture-from", help="Read all GitHub release pages for OWNER/REPO into --releases")
    parser.add_argument("--output", type=Path, default=ROOT/"artifacts/ReleaseHistoryValidation.json")
    args = parser.parse_args()
    if args.capture_from:
        capture_pages(args.capture_from, args.releases)
    report = inspect_repository_history(args.releases, platform=args.platform)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
