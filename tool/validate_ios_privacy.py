#!/usr/bin/env python3
"""Validate every privacy manifest in a built iOS app (.xcarchive, .app or .ipa).

Checks, per Apple TN3181 and the privacy manifest reference:
  - each PrivacyInfo.xcprivacy parses, has only known keys and valid values;
  - NSPrivacyAccessedAPITypes is not an empty array and every entry has a known category
    and non-empty reasons (unknown reason codes are warnings: the local table may lag Apple);
  - every manifest listed in tool/ios_privacy_manifests.json is present, new ones are reported;
  - embedded frameworks that import required reason API symbols declare those categories
    in a manifest inside the same framework (a symbol heuristic: it cannot see selectors such
    as systemUptime, so a clean result is not proof of compliance).

Usage: validate_ios_privacy.py <Runner.xcarchive|Runner.app|App.ipa>
           [--config <json>] [--allow-known-vendor-issues] [--json]
Exit:  0 no errors, 1 errors, 2 input unreadable.
"""
import argparse
import json
import plistlib
import struct
import sys
import zipfile
from pathlib import Path, PurePosixPath

DEFAULT_CONFIG = Path(__file__).resolve().parent / "ios_privacy_manifests.json"
MANIFEST = "PrivacyInfo.xcprivacy"
TOP_LEVEL_KEYS = {
    "NSPrivacyTracking",
    "NSPrivacyTrackingDomains",
    "NSPrivacyCollectedDataTypes",
    "NSPrivacyAccessedAPITypes",
}
REASONS = {
    "NSPrivacyAccessedAPICategoryFileTimestamp": {"DDA9.1", "C617.1", "3B52.1", "0A2A.1"},
    "NSPrivacyAccessedAPICategorySystemBootTime": {"35F9.1", "8FFB.1", "3D61.1"},
    "NSPrivacyAccessedAPICategoryDiskSpace": {"85F4.1", "E174.1", "7D9E.1", "B728.1"},
    "NSPrivacyAccessedAPICategoryActiveKeyboards": {"3EC4.1", "54BD.1"},
    "NSPrivacyAccessedAPICategoryUserDefaults": {"CA92.1", "1C8F.1", "C56D.1", "AC6B.1"},
}
PURPOSES = {
    "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
    "NSPrivacyCollectedDataTypePurposeDeveloperAdvertising",
    "NSPrivacyCollectedDataTypePurposeAnalytics",
    "NSPrivacyCollectedDataTypePurposeProductPersonalization",
    "NSPrivacyCollectedDataTypePurposeAppFunctionality",
    "NSPrivacyCollectedDataTypePurposeOther",
}
COLLECTED_DATA_TYPES = {
    f"NSPrivacyCollectedDataType{t}" for t in (
        "Name", "EmailAddress", "PhoneNumber", "PhysicalAddress", "OtherUserContactInfo",
        "Health", "Fitness",
        "PaymentInfo", "CreditInfo", "OtherFinancialInfo",
        "PreciseLocation", "CoarseLocation",
        "SensitiveInfo",
        "Contacts",
        "EmailsOrTextMessages", "PhotosorVideos", "AudioData", "GameplayContent",
        "CustomerSupport", "OtherUserContent",
        "BrowsingHistory",
        "SearchHistory",
        "UserID", "DeviceID",
        "PurchaseHistory",
        "ProductInteraction", "AdvertisingData", "OtherUsageData",
        "CrashData", "PerformanceData", "OtherDiagnosticData",
        "EnvironmentScanning",
        "Hands", "Head",
        "OtherDataTypes",
    )
}
COLLECTED_KEYS = (
    "NSPrivacyCollectedDataType",
    "NSPrivacyCollectedDataTypeLinked",
    "NSPrivacyCollectedDataTypeTracking",
    "NSPrivacyCollectedDataTypePurposes",
)
_FT = "NSPrivacyAccessedAPICategoryFileTimestamp"
_DS = "NSPrivacyAccessedAPICategoryDiskSpace"
SYMBOL_CATEGORIES = {
    **{f"_{s}": _FT for s in ("stat", "fstat", "fstatat", "lstat", "getattrlist",
                               "getattrlistbulk", "fgetattrlist", "getattrlistat")},
    **{f"_{s}": _DS for s in ("statfs", "statvfs", "fstatfs", "fstatvfs")},
    "_NSURLCreationDateKey": _FT,
    "_NSURLContentModificationDateKey": _FT,
    "_NSFileCreationDate": _FT,
    "_NSFileModificationDate": _FT,
    "_NSURLVolumeAvailableCapacityKey": _DS,
    "_NSURLVolumeAvailableCapacityForImportantUsageKey": _DS,
    "_NSURLVolumeAvailableCapacityForOpportunisticUsageKey": _DS,
    "_NSURLVolumeTotalCapacityKey": _DS,
    "_NSFileSystemFreeSize": _DS,
    "_NSFileSystemSize": _DS,
    "_mach_absolute_time": "NSPrivacyAccessedAPICategorySystemBootTime",
    "_OBJC_CLASS_$_NSUserDefaults": "NSPrivacyAccessedAPICategoryUserDefaults",
}


class Finding:
    def __init__(self, severity, ident, path, message):
        self.severity, self.ident, self.path, self.message = severity, ident, path, message

    def as_dict(self):
        return {"severity": self.severity, "id": self.ident, "path": self.path, "message": self.message}

    def __str__(self):
        return f"{self.severity}\t{self.ident}\t{self.path}: {self.message}"


class AppTree:
    """Read-only view of an app bundle's files, from a directory or an .ipa."""

    def __init__(self, files, reader, label):
        self.files, self._reader, self.label = files, reader, label

    def read(self, rel):
        return self._reader(rel)

    @classmethod
    def open(cls, path):
        path = Path(path)
        if path.is_file() and zipfile.is_zipfile(path):
            zf = zipfile.ZipFile(path)
            apps = sorted({n.split("/")[1] for n in zf.namelist()
                           if n.startswith("Payload/") and n.split("/")[1].endswith(".app")})
            if len(apps) != 1:
                raise ValueError(f"expected one Payload/*.app in {path}, found {len(apps)}")
            prefix = f"Payload/{apps[0]}/"
            files = sorted(n[len(prefix):] for n in zf.namelist()
                           if n.startswith(prefix) and not n.endswith("/") and n != prefix)
            return cls(files, lambda rel: zf.read(prefix + rel), f"{path.name}:{apps[0]}")
        if path.suffix == ".xcarchive":
            apps = sorted((path / "Products" / "Applications").glob("*.app"))
            if len(apps) != 1:
                raise ValueError(f"expected one Products/Applications/*.app in {path}, found {len(apps)}")
            path = apps[0]
        if path.suffix != ".app" or not path.is_dir():
            raise ValueError(f"not an .xcarchive, .app or .ipa: {path}")
        files = sorted(p.relative_to(path).as_posix() for p in path.rglob("*")
                       if p.is_file() and not p.is_symlink())
        return cls(files, lambda rel: (path / rel).read_bytes(), path.name)


def check_manifest(rel, data, out):
    def err(ident, msg):
        out.append(Finding("error", ident, rel, msg))

    if not isinstance(data, dict):
        err("MANIFEST-UNREADABLE", "root is not a dictionary")
        return
    for key in sorted(set(data) - TOP_LEVEL_KEYS):
        err("MANIFEST-UNKNOWN-KEY", f"unknown top-level key {key} (TN3181: invalid keys)")

    tracking = data.get("NSPrivacyTracking", False)
    if not isinstance(tracking, bool):
        err("MANIFEST-BAD-VALUE", "NSPrivacyTracking must be a Boolean")
        tracking = bool(tracking)
    domains = data.get("NSPrivacyTrackingDomains", [])
    if not isinstance(domains, list) or not all(isinstance(d, str) for d in domains):
        err("MANIFEST-BAD-VALUE", "NSPrivacyTrackingDomains must be an array of strings")
        domains = []
    for d in domains:
        if not d.strip() or "://" in d or "/" in d or "?" in d:
            err("MANIFEST-BAD-DOMAIN", f"tracking domain {d!r} must be a bare domain without scheme, path or query")
    if tracking and not domains:
        err("MANIFEST-TRACKING-NO-DOMAINS", "NSPrivacyTracking is true but NSPrivacyTrackingDomains is empty")
    if domains and not tracking:
        err("MANIFEST-DOMAINS-NO-TRACKING", "NSPrivacyTrackingDomains has entries but NSPrivacyTracking is false")

    collected = data.get("NSPrivacyCollectedDataTypes", [])
    if not isinstance(collected, list):
        err("MANIFEST-BAD-VALUE", "NSPrivacyCollectedDataTypes must be an array of dictionaries")
        collected = []
    for i, entry in enumerate(collected):
        if not isinstance(entry, dict):
            err("MANIFEST-BAD-VALUE", f"NSPrivacyCollectedDataTypes[{i}] is not a dictionary")
            continue
        label = entry.get("NSPrivacyCollectedDataType", f"entry {i}")
        for key in COLLECTED_KEYS:
            if key not in entry:
                err("MANIFEST-COLLECTED-INCOMPLETE", f"collected type {label} is missing {key}")
        dtype = entry.get("NSPrivacyCollectedDataType")
        if "NSPrivacyCollectedDataType" in entry and (not isinstance(dtype, str) or dtype not in COLLECTED_DATA_TYPES):
            err("MANIFEST-BAD-DATA-TYPE", f"collected type {label!r} is not a data type Apple lists")
        for key in ("NSPrivacyCollectedDataTypeLinked", "NSPrivacyCollectedDataTypeTracking"):
            if key in entry and not isinstance(entry[key], bool):
                err("MANIFEST-BAD-VALUE", f"collected type {label} {key} must be a Boolean")
        purposes = entry.get("NSPrivacyCollectedDataTypePurposes", [])
        if not isinstance(purposes, list) or not purposes:
            err("MANIFEST-COLLECTED-NO-PURPOSE", f"collected type {label} needs at least one purpose")
            purposes = purposes if isinstance(purposes, list) else []
        for p in purposes:
            if not isinstance(p, str) or p not in PURPOSES:
                err("MANIFEST-BAD-PURPOSE", f"collected type {label} has unknown purpose {p!r}")

    if "NSPrivacyAccessedAPITypes" not in data:
        return
    apis = data["NSPrivacyAccessedAPITypes"]
    if not isinstance(apis, list):
        err("MANIFEST-BAD-VALUE", "NSPrivacyAccessedAPITypes must be an array of dictionaries")
        return
    if not apis:
        err("MANIFEST-API-TYPES-EMPTY", "NSPrivacyAccessedAPITypes is an empty array; TN3181 says to remove the key")
    for i, api in enumerate(apis):
        if not isinstance(api, dict):
            err("MANIFEST-BAD-VALUE", f"NSPrivacyAccessedAPITypes[{i}] is not a dictionary")
            continue
        category = api.get("NSPrivacyAccessedAPIType")
        known_reasons = REASONS.get(category) if isinstance(category, str) else None
        if known_reasons is None:
            err("MANIFEST-API-BAD-CATEGORY", f"NSPrivacyAccessedAPITypes[{i}] has unknown category {category!r}")
        reasons = api.get("NSPrivacyAccessedAPITypeReasons")
        if not isinstance(reasons, list) or not reasons or not all(isinstance(r, str) and r.strip() for r in reasons):
            err("MANIFEST-API-NO-REASON", f"{category} must list one or more non-empty reason codes")
            continue
        for r in reasons:
            if known_reasons is not None and r not in known_reasons:
                out.append(Finding("warning", "MANIFEST-API-UNKNOWN-REASON", rel,
                                   f"{r} is not a known reason for {category}; confirm against Apple's current list"))


def declared_categories(data):
    apis = data.get("NSPrivacyAccessedAPITypes") if isinstance(data, dict) else None
    if not isinstance(apis, list):
        return set()
    return {a.get("NSPrivacyAccessedAPIType") for a in apis
            if isinstance(a, dict) and isinstance(a.get("NSPrivacyAccessedAPIType"), str)}


def macho_undefined_symbols(blob):
    """Undefined external symbols of every arm64/x86_64 slice in a (fat) Mach-O."""
    if len(blob) < 8:
        raise ValueError("file too small for Mach-O")
    slices = []
    magic = struct.unpack(">I", blob[:4])[0]
    if magic in (0xCAFEBABE, 0xCAFEBABF):
        wide = magic == 0xCAFEBABF
        count = struct.unpack(">I", blob[4:8])[0]
        step = 32 if wide else 20
        for i in range(count):
            base = 8 + i * step
            if wide:
                off, size = struct.unpack(">QQ", blob[base + 8:base + 24])
            else:
                off, size = struct.unpack(">II", blob[base + 8:base + 16])
            slices.append(blob[off:off + size])
    else:
        slices.append(blob)
    symbols = set()
    for s in slices:
        if struct.unpack("<I", s[:4])[0] != 0xFEEDFACF:
            raise ValueError("not a 64-bit Mach-O slice")
        ncmds = struct.unpack("<I", s[16:20])[0]
        off = 32
        for _ in range(ncmds):
            cmd, size = struct.unpack("<II", s[off:off + 8])
            if cmd == 0x2:  # LC_SYMTAB
                symoff, nsyms, stroff, _ = struct.unpack("<IIII", s[off + 8:off + 24])
                for i in range(nsyms):
                    strx, ntype = struct.unpack("<IB", s[symoff + i * 16:symoff + i * 16 + 5])
                    if ntype & 0x0E == 0 and ntype & 0x01:  # N_UNDF | N_EXT
                        end = s.index(b"\0", stroff + strx)
                        symbols.add(s[stroff + strx:end].decode("utf-8", "replace"))
            off += size
    return symbols


def check_frameworks(tree, manifests, out):
    frameworks = sorted({f.split("/")[1] for f in tree.files
                         if f.startswith("Frameworks/") and f.split("/")[1].endswith(".framework")})
    for fw in frameworks:
        base = f"Frameworks/{fw}/"
        info_rel = base + "Info.plist"
        try:
            executable = plistlib.loads(tree.read(info_rel)).get("CFBundleExecutable") or fw[:-len(".framework")]
            symbols = macho_undefined_symbols(tree.read(base + executable))
        except Exception as exc:
            out.append(Finding("warning", "FRAMEWORK-UNSCANNED", base.rstrip("/"), f"could not scan binary ({exc})"))
            continue
        used = {}
        for sym in symbols:
            if sym in SYMBOL_CATEGORIES:
                used.setdefault(SYMBOL_CATEGORIES[sym], set()).add(sym.lstrip("_"))
        declared = set()
        for rel, data in manifests.items():
            if rel.startswith(base):
                declared |= declared_categories(data)
        for category in sorted(set(used) - declared):
            where = "has no privacy manifest" if not any(r.startswith(base) for r in manifests) \
                else "does not declare it"
            out.append(Finding("error", "FRAMEWORK-REQUIRED-REASON-UNDECLARED", base.rstrip("/"),
                               f"imports {', '.join(sorted(used[category]))} ({category}) but {where}"))


def validate(tree, config, allow_known=False):
    out = []
    manifests = {}
    for rel in tree.files:
        if PurePosixPath(rel).name != MANIFEST:
            continue
        try:
            data = plistlib.loads(tree.read(rel))
        except Exception as exc:
            out.append(Finding("error", "MANIFEST-UNREADABLE", rel, f"cannot parse ({exc})"))
            continue
        manifests[rel] = data
        try:
            check_manifest(rel, data, out)
        except Exception as exc:  # one malformed manifest must not hide the report for the others
            out.append(Finding("error", "VALIDATOR-INTERNAL", rel, f"check failed ({type(exc).__name__}: {exc})"))

    if config.get("require_app_manifest", True) and MANIFEST not in manifests:
        out.append(Finding("error", "APP-MANIFEST-MISSING", MANIFEST, "the app bundle has no top-level privacy manifest"))
    present = set(manifests) | {f for f in tree.files if PurePosixPath(f).name == MANIFEST}
    expected = set(config.get("expected_manifests", []))
    for rel in sorted(expected - present):
        out.append(Finding("error", "MANIFEST-MISSING", rel, "expected SDK manifest is not in the build"))
    for rel in sorted(present - expected - {MANIFEST}):
        out.append(Finding("warning", "MANIFEST-UNLISTED", rel,
                           "not in expected_manifests; review it and add it to tool/ios_privacy_manifests.json"))
    stripped = set(config.get("strip_empty_accessed_api_types", [])) | set(
        config.get("strip_empty_in_embedded_frameworks", []))
    known = config.get("known_vendor_binary_issues", {})
    for f in out:
        if f.ident != "MANIFEST-API-TYPES-EMPTY":
            continue
        if f.path in stripped:
            f.message += "; it is on the build-time patch list, so the patch phase did not run on this build"
        elif f.path in known:
            if allow_known:
                f.severity = "accepted"
            f.message += f"; known vendor issue: {known[f.path]}"

    check_frameworks(tree, manifests, out)
    return out, len(manifests)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("target")
    ap.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    ap.add_argument("--allow-known-vendor-issues", action="store_true",
                    help="report known_vendor_binary_issues as accepted instead of errors")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)
    try:
        config = json.loads(args.config.read_text(encoding="utf-8"))
        tree = AppTree.open(args.target)
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    findings, count = validate(tree, config, args.allow_known_vendor_issues)
    order = {"error": 0, "warning": 1, "accepted": 2}
    findings.sort(key=lambda f: (order[f.severity], f.path, f.ident))
    totals = {s: sum(f.severity == s for f in findings) for s in order}
    if args.json:
        print(json.dumps({"app": tree.label, "manifests": count, "totals": totals,
                          "findings": [f.as_dict() for f in findings]}, indent=2))
    else:
        for f in findings:
            print(f)
        print(f"{tree.label}: {count} manifests, {totals['error']} errors, "
              f"{totals['warning']} warnings, {totals['accepted']} accepted")
    return 1 if totals["error"] else 0


if __name__ == "__main__":
    sys.exit(main())
