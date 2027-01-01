#!/usr/bin/env python3
"""Synthetic release-policy controls and a temporary Git fixture; never publish."""
import copy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from release_history import (
    ReleaseHistoryError, canonical_tag, inspect_repository_history, parse_tag,
    release_records, validate_history, validate_notes, decode_pages,
)


def source(*, major=0, minor=1, patch=0, beta=1, build=10):
    return dict(major=major, minor=minor, patch=patch,
                prerelease=[] if beta is None else ["beta", str(beta)],
                build=build, product="Axiom")


def published(tag, value, when="2026-12-01T12:00:00Z"):
    return {"tag_name":tag, "draft":False, "prerelease":bool(value["prerelease"]),
            "published_at":when}


class ReleaseHistoryTests(unittest.TestCase):
    def check(self, candidate, entries=()):
        tags = [tag for tag, value, when in entries]
        versions = {tag:value for tag, value, when in entries}
        records = [published(tag,value,when) for tag,value,when in entries]
        return validate_history(candidate, tags, [records], versions)

    def test_windows_and_mac_keep_distinct_tags_and_same_platform_baselines(self):
        old = source(build=79)
        mac, pc = "v0.1.0-beta.1", "windows-v0.1.0-beta.1"
        first = validate_history(source(build=83), [mac], [published(mac, old)],
                                 {mac:old}, platform="windows")
        self.assertEqual(first["target"], pc)
        self.assertEqual(first["notesComparisonBase"], "initial")
        versions = {mac:old, pc:source(build=83)}
        data = [published(k,v) for k,v in versions.items()]
        for target,platform in ((pc,"windows"),(mac,"macos")):
            report = validate_history(source(beta=2,build=84), list(versions), data,
                                      versions, platform=platform)
            self.assertEqual(report["notesComparisonBase"],target)
            self.assertEqual(report["maximumPublishedBuild"],83)
            with self.assertRaisesRegex(ReleaseHistoryError,"must exceed"):
                validate_history(source(beta=2,build=83), list(versions), data,
                                 versions, platform=platform)
        with self.assertRaisesRegex(ReleaseHistoryError,"cannot be reused"):
            validate_history(source(build=84),list(versions),data,versions,platform="windows")
        with self.assertRaisesRegex(ReleaseHistoryError,"disagrees"):
            validate_history(source(beta=2,build=84),list(versions),data,
                             {**versions,pc:source(beta=2,build=83)})

    def test_reject_ambiguous_platform_names(self):
        for tag in ("win-v0.1.0","windows-0.1.0","windows-windows-v0.1.0","windows-v0.1.0-beta.0"):
            with self.subTest(tag=tag),self.assertRaises(ReleaseHistoryError):
                validate_history(source(build=83),[tag],[published(tag,source())],{tag:source()})
        with self.assertRaisesRegex(ReleaseHistoryError,"Unknown release platform"):
            canonical_tag(source(),platform="x64")

    def test_first_beta_is_one_and_has_an_initial_baseline(self):
        result = self.check(source(build=1))
        self.assertEqual(result["notesComparisonBase"], "initial")
        self.assertEqual(result["maximumPublishedBuild"], 0)
        self.assertFalse(result["fullReleaseGatePassed"])
        with self.assertRaisesRegex(ReleaseHistoryError, "starts at Beta 1"):
            self.check(source(beta=2))

    def test_same_version_beta_advances_exactly_once(self):
        history = [("v0.1.0-beta.1",source(build=10),"2026-12-01T00:00:00Z")]
        self.assertEqual(self.check(source(beta=2,build=11),history)["notesComparisonBase"], "v0.1.0-beta.1")
        with self.assertRaisesRegex(ReleaseHistoryError, "advance by one"):
            self.check(source(beta=3,build=11),history)

    def test_double_digit_beta_is_numeric_and_publication_ties_are_numeric(self):
        history = [(f"v0.1.0-beta.{n}",source(beta=n,build=n),"2026-12-01T00:00:00Z")
                   for n in range(1,11)]
        result = self.check(source(beta=11,build=11),history)
        self.assertEqual(result["previousReleaseInSameChannel"], "v0.1.0-beta.10")

    def test_new_version_resets_beta_number_and_keeps_previous_beta_baseline(self):
        history = [("v0.1.0-beta.1",source(build=10),"2026-12-01T00:00:00Z"),
                   ("v0.1.0",source(beta=None,build=11),"2026-12-02T00:00:00Z")]
        result = self.check(source(minor=2,build=12),history)
        self.assertEqual(result["notesComparisonBase"], "v0.1.0-beta.1")
        with self.assertRaisesRegex(ReleaseHistoryError, "starts at Beta 1"):
            self.check(source(minor=2,beta=2,build=12),history)

    def test_stable_compares_to_previous_stable_and_beta_cannot_follow_it(self):
        history = [("v0.0.9",source(minor=0,patch=9,beta=None,build=8),"2026-11-01T00:00:00Z"),
                   ("v0.1.0-beta.1",source(build=10),"2026-12-01T00:00:00Z")]
        self.assertEqual(self.check(source(beta=None,build=11),history)["notesComparisonBase"], "v0.0.9")
        history.append(("v0.1.0",source(beta=None,build=11),"2026-12-02T00:00:00Z"))
        with self.assertRaisesRegex(ReleaseHistoryError, "cannot follow"):
            self.check(source(beta=2,build=12),history)

    def test_build_number_exceeds_all_published_builds(self):
        history = [("v0.0.9",source(minor=0,patch=9,beta=None,build=42),"2026-11-01T00:00:00Z")]
        for build in (1,41,42):
            with self.subTest(build=build), self.assertRaisesRegex(ReleaseHistoryError, "must exceed"):
                self.check(source(build=build),history)
        self.assertEqual(self.check(source(build=43),history)["maximumPublishedBuild"],42)

    def test_target_tag_and_release_cannot_be_reused_even_when_draft(self):
        value=source()
        with self.assertRaisesRegex(ReleaseHistoryError,"cannot be reused"):
            validate_history(value,["v0.1.0-beta.1"],[],{})
        draft=published("v0.1.0-beta.1",value)
        draft.update(draft=True,published_at=None)
        with self.assertRaisesRegex(ReleaseHistoryError,"cannot be reused"):
            validate_history(value,[],[draft],{})
        other=copy.deepcopy(draft);other["tag_name"]="v9.0.0-beta.1"
        self.assertEqual(validate_history(value,[],[other],{})["publishedReleaseCount"],0)

    def test_published_channel_must_match_tag(self):
        old=source()
        entry=published("v0.1.0-beta.1",old);entry["prerelease"]=False
        with self.assertRaisesRegex(ReleaseHistoryError,"channel disagrees"):
            validate_history(source(beta=2,build=11),["v0.1.0-beta.1"],[entry],{"v0.1.0-beta.1":old})

    def test_published_tag_requires_actual_matching_source(self):
        tag="v0.1.0-beta.1";old=source();entry=published(tag,old);candidate=source(beta=2,build=11)
        for tags,versions in (([],{tag:old}),([tag],{}),([tag],{tag:source(beta=2)})):
            with self.subTest(tags=tags,versions=versions),self.assertRaises(ReleaseHistoryError):
                validate_history(candidate,tags,[entry],versions)

    def test_noncontiguous_old_beta_sequence_is_not_silently_skipped(self):
        history=[("v0.1.0-beta.1",source(beta=1,build=1),"2026-12-01T00:00:00Z"),
                 ("v0.1.0-beta.3",source(beta=3,build=3),"2026-12-02T00:00:00Z")]
        with self.assertRaisesRegex(ReleaseHistoryError,"not contiguous"):
            self.check(source(beta=4,build=4),history)

    def test_invalid_core_build_beta_and_tags_are_rejected(self):
        for tag in ("0.1.0-beta.1","v01.0.0","v0.1.0-beta.01","v0.1.0-beta.0","v0.1.0+metadata"):
            with self.subTest(tag=tag),self.assertRaises(ReleaseHistoryError):
                parse_tag(tag)
        for key,value in (("build",True),("build",0),("major",True),("prerelease",["beta","01"])):
            bad=source();bad[key]=value
            with self.subTest(key=key,value=value),self.assertRaises(ReleaseHistoryError):
                canonical_tag(bad)

    def test_pagination_flags_publication_dates_and_duplicates_are_checked(self):
        tag="v0.1.0-beta.1";old=source();entry=published(tag,old);candidate=source(beta=2,build=11)
        self.assertEqual(release_records([[entry],[]]),[entry])
        with self.assertRaises(ReleaseHistoryError):
            release_records([[entry],{"invalid":"mixed page"}])
        for key,value in (("draft","false"),("prerelease",1),("published_at","2026-12-01T12:00:00")):
            bad=dict(entry);bad[key]=value
            with self.subTest(key=key),self.assertRaises(ReleaseHistoryError):
                validate_history(candidate,[tag],[bad],{tag:old})
        with self.assertRaisesRegex(ReleaseHistoryError,"Duplicate"):
            validate_history(candidate,[tag],[entry,entry],{tag:old})

    def test_notes_declare_only_the_actual_same_channel_base(self):
        result=self.check(source())
        self.assertEqual(validate_notes("# First Beta\n<!-- axiom-previous-release: initial -->\n",result),"initial")
        for text in ("# Missing marker","<!-- axiom-previous-release: v0.0.9 -->",
                     "<!-- axiom-previous-release: initial -->\n<!-- axiom-previous-release: initial -->"):
            with self.subTest(text=text),self.assertRaises(ReleaseHistoryError):
                validate_notes(text,result)

    def test_paginated_response_requires_one_or_more_complete_arrays(self):
        self.assertEqual(decode_pages("[]"), [[]])
        for gap in ("", " ", "\n"):
            self.assertEqual(decode_pages('[{"draft":true}]'+gap+'[{"draft":false}]'),
                             [[{"draft":True}], [{"draft":False}]])
        for malformed in ["", "   ", "{}", "null", "[]\\n[]", "[{}] [", "[] garbage", "[[{}]]", "[false]"]:
            with self.subTest(response=malformed), self.assertRaises(ReleaseHistoryError):
                decode_pages(malformed)

    def test_source_validation_is_not_removed_by_python_optimization(self):
        program = """from version import validated_source
import json, sys
for case in json.loads(sys.stdin.read()):
    try:
        validated_source(case)
    except ValueError:
        continue
    raise SystemExit('Invalid source passed under -O')
"""
        cases = [dict(source(), **{field:value}) for field,value in
                 [('major',-1), ('patch',True), ('build',0), ('product','Wrong'), ('prerelease',['beta','01'])]]
        subprocess.run([sys.executable, '-O', '-c', program], input=json.dumps(cases),
                       cwd=Path(__file__).parent, text=True, check=True)

    def test_actual_git_tag_read_uses_its_old_canonical_version(self):
        with tempfile.TemporaryDirectory(prefix="axiom-release-history-control-") as temporary:
            root=Path(temporary)
            def git(*args):
                return subprocess.run(["git","-c","user.name=Axiom fixture",
                    "-c","user.email=fixture@example.invalid",*args],cwd=root,check=True,
                    text=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE).stdout
            git("init")
            path=root/"Sources/AxiomVersion/Resources/Version.json"
            path.parent.mkdir(parents=True)
            path.write_text(json.dumps(source(build=10)))
            git("add",".");git("commit","--no-gpg-sign","-m","Synthetic prior release")
            git("tag","v0.1.0-beta.1")
            path.write_text(json.dumps(source(beta=2,build=11)))
            git("add",".");git("commit","--no-gpg-sign","-m","Synthetic candidate")
            api=root/"release-pages.json"
            api.write_text(json.dumps([[published("v0.1.0-beta.1",source(build=10))]]))
            report=inspect_repository_history(api,root=root)
            self.assertEqual(report["target"],"v0.1.0-beta.2")
            self.assertEqual(report["maximumPublishedBuild"],10)
            self.assertEqual(report["sourceCommit"],git("rev-parse","HEAD").strip())
            self.assertFalse(report["fullReleaseGatePassed"])


if __name__=="__main__":
    result=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(ReleaseHistoryTests))
    print(json.dumps({"kind":"synthetic-release-history-controls","testsRun":result.testsRun,
        "failures":len(result.failures),"errors":len(result.errors),"passed":result.wasSuccessful(),
        "publishedAnyRelease":False,"fullReleaseGatePassed":False}))
    sys.exit(0 if result.wasSuccessful() else 1)
