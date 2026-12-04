#!/usr/bin/env python3
"""Remove empty NSPrivacyAccessedAPITypes arrays from listed SDK resource bundles.

Runs as the last Runner build phase, before Xcode signs the app. Apple TN3181 treats an
empty array as an invalid manifest and says to remove the key. Only the allowlisted
manifests in tool/ios_privacy_manifests.json are touched, and only when the value is
exactly an empty array. Manifests inside embedded frameworks are refused: they belong to
binaries that may carry a vendor signature.

Usage: patch_ios_privacy_manifests.py <path/to/Runner.app> [--config <json>]
Exit:  0 done (warnings allowed), 1 bad config or unreadable manifest.
"""
import argparse
import json
import os
import plistlib
import sys
import tempfile
from pathlib import Path, PurePosixPath

KEY = "NSPrivacyAccessedAPITypes"
DEFAULT_CONFIG = Path(__file__).resolve().parent / "ios_privacy_manifests.json"


def _allowed_entry(entry):
    parts = PurePosixPath(entry).parts
    if PurePosixPath(entry).is_absolute() or ".." in parts:
        return False
    if parts and parts[0] == "Frameworks":
        return False
    return not any(p.endswith(".framework") for p in parts)


def _load(path):
    raw = path.read_bytes()
    fmt = plistlib.FMT_BINARY if raw.startswith(b"bplist") else plistlib.FMT_XML
    return plistlib.loads(raw), fmt


def _write_atomic(path, data, fmt):
    # replace instead of writing in place, so a cloned or linked build product is never modified
    mode = path.stat().st_mode
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".PrivacyInfo.", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as fh:
            plistlib.dump(data, fh, fmt=fmt, sort_keys=False)
        os.chmod(tmp, mode & 0o7777)
        os.replace(tmp, str(path))
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def patch(app_dir, entries, log=print):
    """Return (removed, failed) counts."""
    removed = failed = 0
    for entry in entries:
        if not _allowed_entry(entry):
            log(f"error: refusing {entry}: only resource bundles outside Frameworks/ may be patched")
            failed += 1
            continue
        path = app_dir / entry
        if path.is_symlink():
            log(f"error: refusing {entry}: manifest is a symlink")
            failed += 1
            continue
        if not path.is_file():
            log(f"warning: {entry} not found; remove it from the allowlist if the dependency is gone")
            continue
        try:
            data, fmt = _load(path)
        except Exception as exc:
            log(f"error: cannot read {entry}: {exc}")
            failed += 1
            continue
        if not isinstance(data, dict):
            log(f"error: {entry}: root is not a dictionary")
            failed += 1
            continue
        if KEY not in data:
            continue
        value = data[KEY]
        if value == []:
            del data[KEY]
            _write_atomic(path, data, fmt)
            removed += 1
        elif isinstance(value, list):
            log(f"warning: {entry} now declares {len(value)} API type(s); left unchanged, remove it from the allowlist")
        else:
            log(f"warning: {entry}: {KEY} is not an array; left unchanged for the validator to report")
    return removed, failed


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("app", type=Path)
    ap.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    args = ap.parse_args(argv)
    try:
        entries = json.loads(args.config.read_text(encoding="utf-8"))["strip_empty_accessed_api_types"]
        if not isinstance(entries, list) or not all(isinstance(e, str) for e in entries):
            raise ValueError("strip_empty_accessed_api_types must be a list of strings")
    except Exception as exc:
        print(f"error: bad config {args.config}: {exc}")
        return 1
    if not args.app.is_dir():
        print(f"error: app bundle not found: {args.app}")
        return 1
    removed, failed = patch(args.app, entries)
    print(f"note: removed empty {KEY} from {removed} of {len(entries)} allowlisted manifests")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
