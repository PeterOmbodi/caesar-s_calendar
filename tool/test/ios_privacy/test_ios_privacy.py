"""Tests for tool/validate_ios_privacy.py and tool/patch_ios_privacy_manifests.py.

Run: python3 -m unittest discover -s tool/test/ios_privacy
"""
import importlib.util
import io
import json
import os
import plistlib
import shutil
import struct
import tempfile
import unittest
import unittest.mock
import zipfile
from contextlib import redirect_stdout
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOL = HERE.parents[1]
FIXTURES = HERE / "fixtures"
CONFIG = json.loads((FIXTURES / "config.json").read_text())
APP = "Products/Applications/Runner.app"
KEY = "NSPrivacyAccessedAPITypes"


def _load(name, filename):
    spec = importlib.util.spec_from_file_location(name, TOOL / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


validator = _load("validate_ios_privacy", "validate_ios_privacy.py")
patcher = _load("patch_ios_privacy_manifests", "patch_ios_privacy_manifests.py")


def macho(symbols):
    strtab = b"\0" + b"".join(s.encode() + b"\0" for s in symbols)
    nlist, strx = b"", 1
    for s in symbols:
        nlist += struct.pack("<IBBhQ", strx, 0x01, 0, 0, 0)
        strx += len(s) + 1
    symoff = 56
    header = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C, 0, 6, 1, 24, 0, 0)
    symtab = struct.pack("<IIIIII", 2, 24, symoff, len(symbols), symoff + len(nlist), len(strtab))
    return header + symtab + nlist + strtab


class Workspace(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)

    def copy(self, fixture):
        dst = self.tmp / fixture
        shutil.copytree(FIXTURES / fixture, dst)
        return dst

    @staticmethod
    def read(path):
        return plistlib.loads(path.read_bytes())

    @staticmethod
    def write(path, data, fmt=plistlib.FMT_XML):
        path.write_bytes(plistlib.dumps(data, fmt=fmt))

    def findings(self, target, config=CONFIG, allow_known=False):
        found, _ = validator.validate(validator.AppTree.open(target), config, allow_known)
        return {(f.severity, f.ident, f.path) for f in found}


class ValidatorTest(Workspace):
    def test_valid_archive_is_clean(self):
        self.assertEqual(self.findings(FIXTURES / "valid.xcarchive"), set())

    def test_invalid_archive_reports_each_problem(self):
        self.assertEqual(self.findings(FIXTURES / "invalid.xcarchive"), {
            ("error", "APP-MANIFEST-MISSING", "PrivacyInfo.xcprivacy"),
            ("error", "MANIFEST-API-TYPES-EMPTY", "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"),
            ("error", "MANIFEST-API-TYPES-EMPTY",
             "Frameworks/Vendor.framework/Vendor_Privacy.bundle/PrivacyInfo.xcprivacy"),
            ("error", "MANIFEST-MISSING", "Frameworks/Vendor.framework/PrivacyInfo.xcprivacy"),
            ("warning", "MANIFEST-UNLISTED",
             "Frameworks/Vendor.framework/Vendor_Privacy.bundle/PrivacyInfo.xcprivacy"),
            ("error", "FRAMEWORK-REQUIRED-REASON-UNDECLARED", "Frameworks/Lib.framework"),
        })

    def test_undeclared_categories_are_reported_separately(self):
        tree = validator.AppTree.open(FIXTURES / "invalid.xcarchive")
        found, _ = validator.validate(tree, CONFIG)
        messages = [f.message for f in found if f.ident == "FRAMEWORK-REQUIRED-REASON-UNDECLARED"]
        self.assertEqual(sorted(messages), [
            "imports fstat (NSPrivacyAccessedAPICategoryFileTimestamp) but has no privacy manifest",
            "imports statfs (NSPrivacyAccessedAPICategoryDiskSpace) but has no privacy manifest",
        ])

    def test_allow_known_downgrades_only_listed_vendor_manifest(self):
        found = self.findings(FIXTURES / "invalid.xcarchive", allow_known=True)
        self.assertIn(("accepted", "MANIFEST-API-TYPES-EMPTY",
                       "Frameworks/Vendor.framework/Vendor_Privacy.bundle/PrivacyInfo.xcprivacy"), found)
        self.assertIn(("error", "MANIFEST-API-TYPES-EMPTY", "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"), found)

    def test_ipa_input(self):
        ipa = self.tmp / "App.ipa"
        app = FIXTURES / "valid.xcarchive" / APP
        with zipfile.ZipFile(ipa, "w") as zf:
            for path in app.rglob("*"):
                if path.is_file():
                    zf.write(path, f"Payload/Runner.app/{path.relative_to(app).as_posix()}")
        self.assertEqual(self.findings(ipa), set())

    def test_framework_declaring_wrong_category(self):
        app = self.copy("valid.xcarchive") / APP
        (app / "Frameworks/Vendor.framework/Vendor").write_bytes(macho(["_stat", "_statfs"]))
        self.assertEqual(self.findings(app),
                         {("error", "FRAMEWORK-REQUIRED-REASON-UNDECLARED", "Frameworks/Vendor.framework")})

    def test_manifest_value_rules(self):
        app = self.copy("valid.xcarchive") / APP
        rel = "Sdk_Sdk.bundle/PrivacyInfo.xcprivacy"
        base = self.read(app / rel)
        cases = {
            "MANIFEST-UNKNOWN-KEY": {"NSPrivacyTrackingEnabled": True},
            "MANIFEST-TRACKING-NO-DOMAINS": {"NSPrivacyTracking": True},
            "MANIFEST-DOMAINS-NO-TRACKING": {"NSPrivacyTrackingDomains": ["ads.example.com"]},
            "MANIFEST-BAD-DOMAIN": {"NSPrivacyTracking": True, "NSPrivacyTrackingDomains": ["https://ads.example.com/"]},
            "MANIFEST-API-NO-REASON": {KEY: [{"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
                                              "NSPrivacyAccessedAPITypeReasons": []}]},
            "MANIFEST-API-BAD-CATEGORY": {KEY: [{"NSPrivacyAccessedAPIType": "UserDefaults",
                                                 "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]}]},
            "MANIFEST-COLLECTED-NO-PURPOSE": {"NSPrivacyCollectedDataTypes": [
                dict(base["NSPrivacyCollectedDataTypes"][0], NSPrivacyCollectedDataTypePurposes=[])]},
        }
        for ident, change in cases.items():
            with self.subTest(ident):
                self.write(app / rel, {**base, **change})
                self.assertIn(("error", ident, rel), self.findings(app))

    def test_invented_collected_data_type_fails(self):
        archive = self.copy("valid.xcarchive")
        rel = "Sdk_Sdk.bundle/PrivacyInfo.xcprivacy"
        data = self.read(archive / APP / rel)
        data["NSPrivacyCollectedDataTypes"][0]["NSPrivacyCollectedDataType"] = "NSPrivacyCollectedDataTypeDoesNotExist"
        self.write(archive / APP / rel, data)
        self.assertEqual(self.findings(archive), {("error", "MANIFEST-BAD-DATA-TYPE", rel)})
        with redirect_stdout(io.StringIO()):
            self.assertEqual(validator.main([str(archive), "--config", str(FIXTURES / "config.json")]), 1)

    def test_non_string_values_are_findings_not_crashes(self):
        archive = self.copy("valid.xcarchive")
        app = archive / APP
        sdk = "Sdk_Sdk.bundle/PrivacyInfo.xcprivacy"
        vendor = "Frameworks/Vendor.framework/PrivacyInfo.xcprivacy"
        data = self.read(app / sdk)
        data["NSPrivacyCollectedDataTypes"][0]["NSPrivacyCollectedDataType"] = ["NSPrivacyCollectedDataTypeName"]
        data["NSPrivacyCollectedDataTypes"][0]["NSPrivacyCollectedDataTypePurposes"] = [{"purpose": "x"}]
        data[KEY][0]["NSPrivacyAccessedAPIType"] = {"type": "NSPrivacyAccessedAPICategoryUserDefaults"}
        self.write(app / sdk, data)
        data = self.read(app / vendor)
        data[KEY][0]["NSPrivacyAccessedAPIType"] = ["NSPrivacyAccessedAPICategoryFileTimestamp"]
        self.write(app / vendor, data)

        self.assertEqual(self.findings(archive), {
            ("error", "MANIFEST-BAD-DATA-TYPE", sdk),
            ("error", "MANIFEST-BAD-PURPOSE", sdk),
            ("error", "MANIFEST-API-BAD-CATEGORY", sdk),
            ("error", "MANIFEST-API-BAD-CATEGORY", vendor),
            ("error", "FRAMEWORK-REQUIRED-REASON-UNDECLARED", "Frameworks/Vendor.framework"),
        })
        out = io.StringIO()
        with redirect_stdout(out):
            code = validator.main([str(archive), "--config", str(FIXTURES / "config.json"), "--json"])
        report = json.loads(out.getvalue())
        self.assertEqual(code, 1)
        self.assertEqual(report["totals"]["error"], 5)
        self.assertEqual(report["manifests"], 4)

    def test_unexpected_check_failure_keeps_the_report(self):
        rel = "Sdk_Sdk.bundle/PrivacyInfo.xcprivacy"
        original = validator.check_manifest

        def flaky(path, data, out):
            if path == rel:
                raise RuntimeError("boom")
            original(path, data, out)

        with unittest.mock.patch.object(validator, "check_manifest", flaky):
            found = self.findings(FIXTURES / "invalid.xcarchive")
        self.assertIn(("error", "VALIDATOR-INTERNAL", rel), found)
        self.assertIn(("error", "MANIFEST-API-TYPES-EMPTY", "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"), found)
        self.assertIn(("error", "FRAMEWORK-REQUIRED-REASON-UNDECLARED", "Frameworks/Lib.framework"), found)

    def test_unknown_reason_code_is_a_warning(self):
        app = self.copy("valid.xcarchive") / APP
        rel = "Sdk_Sdk.bundle/PrivacyInfo.xcprivacy"
        data = self.read(app / rel)
        data[KEY][0]["NSPrivacyAccessedAPITypeReasons"] = ["ZZZZ.1"]
        self.write(app / rel, data)
        self.assertEqual(self.findings(app), {("warning", "MANIFEST-API-UNKNOWN-REASON", rel)})

    def test_unreadable_manifest(self):
        app = self.copy("valid.xcarchive") / APP
        (app / "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy").write_text("<plist><dict><key>")
        self.assertIn(("error", "MANIFEST-UNREADABLE", "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"),
                      self.findings(app))

    def test_exit_codes(self):
        config = str(FIXTURES / "config.json")
        with redirect_stdout(io.StringIO()):
            self.assertEqual(validator.main([str(FIXTURES / "valid.xcarchive"), "--config", config]), 0)
            self.assertEqual(validator.main([str(FIXTURES / "invalid.xcarchive"), "--config", config]), 1)
        with redirect_stdout(io.StringIO()), unittest.mock.patch("sys.stderr", io.StringIO()):
            self.assertEqual(validator.main([str(self.tmp / "missing.xcarchive"), "--config", config]), 2)


class PatchTest(Workspace):
    def patch(self, app, entries):
        log = []
        removed, failed = patcher.patch(app, entries, log=log.append)
        return removed, failed, log

    def test_removes_only_empty_array_and_keeps_other_keys(self):
        app = self.copy("invalid.xcarchive") / APP
        rel = "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"
        before = self.read(app / rel)
        removed, failed, _ = self.patch(app, [rel])
        self.assertEqual((removed, failed), (1, 0))
        before.pop(KEY)
        self.assertEqual(self.read(app / rel), before)
        found = self.findings(app)
        self.assertNotIn(("error", "MANIFEST-API-TYPES-EMPTY", rel), found)

    def test_second_run_changes_nothing(self):
        app = self.copy("invalid.xcarchive") / APP
        rel = "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"
        self.patch(app, [rel])
        snapshot = (app / rel).read_bytes()
        self.assertEqual(self.patch(app, [rel])[:2], (0, 0))
        self.assertEqual((app / rel).read_bytes(), snapshot)

    def test_refuses_framework_manifests(self):
        app = self.copy("invalid.xcarchive") / APP
        rel = "Frameworks/Vendor.framework/Vendor_Privacy.bundle/PrivacyInfo.xcprivacy"
        before = (app / rel).read_bytes()
        for entry in (rel, "Other.bundle/Nested.framework/PrivacyInfo.xcprivacy", "../PrivacyInfo.xcprivacy"):
            with self.subTest(entry):
                removed, failed, log = self.patch(app, [entry])
                self.assertEqual((removed, failed), (0, 1))
                self.assertTrue(log[0].startswith("error: refusing"))
        self.assertEqual((app / rel).read_bytes(), before)

    def test_leaves_non_empty_declarations_untouched(self):
        app = self.copy("valid.xcarchive") / APP
        rel = "Sdk_Sdk.bundle/PrivacyInfo.xcprivacy"
        before = (app / rel).read_bytes()
        removed, failed, log = self.patch(app, [rel])
        self.assertEqual((removed, failed), (0, 0))
        self.assertEqual((app / rel).read_bytes(), before)
        self.assertIn("now declares 1 API type", log[0])

    def test_missing_manifest_is_a_warning(self):
        app = self.copy("valid.xcarchive") / APP
        removed, failed, log = self.patch(app, ["Gone_Gone.bundle/PrivacyInfo.xcprivacy"])
        self.assertEqual((removed, failed), (0, 0))
        self.assertTrue(log[0].startswith("warning:"))

    def test_keeps_binary_format(self):
        app = self.copy("invalid.xcarchive") / APP
        rel = "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"
        self.write(app / rel, self.read(app / rel), fmt=plistlib.FMT_BINARY)
        self.patch(app, [rel])
        raw = (app / rel).read_bytes()
        self.assertTrue(raw.startswith(b"bplist"))
        self.assertNotIn(KEY, plistlib.loads(raw))

    def test_refuses_symlinked_manifest(self):
        app = self.copy("invalid.xcarchive") / APP
        rel = "Plugin_Plugin.bundle/PrivacyInfo.xcprivacy"
        target = self.tmp / "outside.xcprivacy"
        shutil.move(str(app / rel), target)
        os.symlink(target, app / rel)
        self.assertEqual(self.patch(app, [rel])[:2], (0, 1))
        self.assertIn(KEY, self.read(target))

    def test_main_rejects_bad_config(self):
        bad = self.tmp / "bad.json"
        bad.write_text('{"strip_empty_accessed_api_types": "x"}')
        with redirect_stdout(io.StringIO()):
            self.assertEqual(patcher.main([str(FIXTURES / "valid.xcarchive" / APP), "--config", str(bad)]), 1)

    def test_project_config_entries_are_valid(self):
        project = json.loads((TOOL / "ios_privacy_manifests.json").read_text())
        bundles = project["strip_empty_accessed_api_types"]
        frameworks = project["strip_empty_in_embedded_frameworks"]
        self.assertTrue(bundles and frameworks)
        self.assertTrue(all(patcher._allowed_entry(e) for e in bundles))
        self.assertTrue(all(patcher._framework_of(e) for e in frameworks))
        self.assertTrue(set(bundles + frameworks) <= set(project["expected_manifests"]))
        self.assertFalse(set(bundles + frameworks) & set(project["known_vendor_binary_issues"]))


class FakeCodesign:
    """Remembers which frameworks have a broken signature, like a real bundle on disk would."""

    def __init__(self, fail_on=None, broken=()):
        self.calls, self.fail_on, self.broken = [], fail_on, set(broken)

    def __call__(self, cmd, capture_output, text):
        self.calls.append(cmd)
        target = cmd[-1]
        failed = self.fail_on is not None and self.fail_on in cmd
        if "--sign" in cmd:
            (self.broken.add if failed else self.broken.discard)(target)
        elif "--verify" in cmd:
            failed = failed or target in self.broken
        return unittest.mock.Mock(returncode=1 if failed else 0, stderr="bad signature" if failed else "", stdout="")


class FrameworkPatchTest(Workspace):
    REL = "Frameworks/Vendor.framework/Vendor_Privacy.bundle/PrivacyInfo.xcprivacy"
    SIGNED = {"EXPANDED_CODE_SIGN_IDENTITY": "ABCDEF0123", "CODE_SIGNING_ALLOWED": "YES"}

    def run_patch(self, app, entries, env=None, fail_on=None, codesign=None):
        log, codesign = [], codesign or FakeCodesign(fail_on)
        removed, failed = patcher.patch_frameworks(app, entries, log=log.append,
                                                   env=self.SIGNED if env is None else env, run=codesign)
        return removed, failed, log, codesign.calls

    def test_strips_and_resigns_the_embedded_copy(self):
        app = self.copy("invalid.xcarchive") / APP
        before = self.read(app / self.REL)
        removed, failed, _, calls = self.run_patch(app, [self.REL])
        self.assertEqual((removed, failed), (1, 0))
        before.pop(KEY)
        self.assertEqual(self.read(app / self.REL), before)
        target = str(app / "Frameworks/Vendor.framework")
        self.assertEqual(calls, [
            [patcher.CODESIGN, "--force", "--sign", "ABCDEF0123",
             "--preserve-metadata=identifier,entitlements,flags", "--timestamp=none", target],
            [patcher.CODESIGN, "--verify", "--strict", target],
        ])

    def test_signs_each_framework_once(self):
        app = self.copy("invalid.xcarchive") / APP
        second = "Frameworks/Vendor.framework/Other.bundle/PrivacyInfo.xcprivacy"
        (app / second).parent.mkdir()
        shutil.copy(app / self.REL, app / second)
        removed, failed, _, calls = self.run_patch(app, [self.REL, second])
        self.assertEqual((removed, failed, len(calls)), (2, 0, 2))

    def test_unchanged_framework_with_valid_signature_is_only_verified(self):
        app = self.copy("invalid.xcarchive") / APP
        self.run_patch(app, [self.REL])
        removed, failed, _, calls = self.run_patch(app, [self.REL])
        target = str(app / "Frameworks/Vendor.framework")
        self.assertEqual((removed, failed), (0, 0))
        self.assertEqual(calls, [[patcher.CODESIGN, "--verify", "--strict", target]])

    def test_rerun_after_failed_signing_repairs_the_signature(self):
        app = self.copy("invalid.xcarchive") / APP
        codesign = FakeCodesign(fail_on="--sign")
        removed, failed, _, _ = self.run_patch(app, [self.REL], codesign=codesign)
        self.assertEqual((removed, failed), (1, 1))
        self.assertNotIn(KEY, self.read(app / self.REL))

        codesign.fail_on, codesign.calls = None, []
        removed, failed, log, calls = self.run_patch(app, [self.REL], codesign=codesign)
        self.assertEqual((removed, failed), (0, 0))
        self.assertEqual([c[1] for c in calls], ["--verify", "--force", "--verify"])
        self.assertIn("invalid signature", log[-1])
        self.assertFalse(codesign.broken)

    def test_rerun_fails_when_the_signature_cannot_be_repaired(self):
        app = self.copy("invalid.xcarchive") / APP
        self.run_patch(app, [self.REL])
        target = str(app / "Frameworks/Vendor.framework")
        codesign = FakeCodesign(fail_on="--sign", broken={target})
        removed, failed, log, calls = self.run_patch(app, [self.REL], codesign=codesign)
        self.assertEqual((removed, failed, len(calls)), (0, 1, 2))
        self.assertTrue(log[-1].startswith("error: codesign --force failed"))

    def test_missing_framework_makes_no_codesign_calls(self):
        app = self.copy("invalid.xcarchive") / APP
        removed, failed, log, calls = self.run_patch(
            app, ["Frameworks/Gone.framework/Gone_Privacy.bundle/PrivacyInfo.xcprivacy"])
        self.assertEqual((removed, failed, calls), (0, 0, []))
        self.assertTrue(log[0].startswith("warning:"))

    def test_skips_signing_when_build_is_unsigned(self):
        for env in ({"CODE_SIGNING_ALLOWED": "NO", "EXPANDED_CODE_SIGN_IDENTITY": "ABC"}, {}):
            with self.subTest(env=env):
                app = self.copy("invalid.xcarchive") / APP
                removed, failed, log, calls = self.run_patch(app, [self.REL], env=env)
                self.assertEqual((removed, failed, calls), (1, 0, []))
                self.assertIn("code signing is off", log[-1])
                shutil.rmtree(self.tmp / "invalid.xcarchive")

    def test_codesign_failure_fails_the_build(self):
        app = self.copy("invalid.xcarchive") / APP
        removed, failed, log, calls = self.run_patch(app, [self.REL], fail_on="--verify")
        self.assertEqual((removed, failed, len(calls)), (1, 1, 2))
        self.assertIn("bad signature", log[-1])

    def test_refuses_entries_outside_one_embedded_framework(self):
        app = self.copy("invalid.xcarchive") / APP
        before = (app / self.REL).read_bytes()
        for entry in ("Plugin_Plugin.bundle/PrivacyInfo.xcprivacy",
                      "Frameworks/Vendor.framework/Nested.framework/PrivacyInfo.xcprivacy",
                      "Frameworks/Vendor.framework/../Lib.framework/PrivacyInfo.xcprivacy",
                      "Frameworks/PrivacyInfo.xcprivacy"):
            with self.subTest(entry):
                removed, failed, log, calls = self.run_patch(app, [entry])
                self.assertEqual((removed, failed, calls), (0, 1, []))
                self.assertTrue(log[0].startswith("error: refusing"))
        self.assertEqual((app / self.REL).read_bytes(), before)

    def test_main_rejects_bad_framework_list(self):
        bad = self.tmp / "bad.json"
        bad.write_text('{"strip_empty_accessed_api_types": [], "strip_empty_in_embedded_frameworks": {}}')
        with redirect_stdout(io.StringIO()):
            self.assertEqual(patcher.main([str(FIXTURES / "valid.xcarchive" / APP), "--config", str(bad)]), 1)


if __name__ == "__main__":
    unittest.main()
