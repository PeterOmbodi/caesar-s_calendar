#!/usr/bin/env python3
"""Remove empty NSPrivacyAccessedAPITypes arrays from listed manifests in the built app.

Runs as the last Runner build phase, after frameworks are embedded and before Xcode signs the
app. Apple TN3181 treats an empty array as an invalid manifest and says to remove the key.
Only the allowlisted manifests in tool/ios_privacy_manifests.json are touched, and only when
the value is exactly an empty array:
  - strip_empty_accessed_api_types: SDK resource bundles outside Frameworks/;
  - strip_empty_in_embedded_frameworks: manifests inside the app's embedded copy of a binary
    framework. Xcode already replaced the vendor signature of that copy with ours when it
    embedded it, so the copy is re-signed the same way. The downloaded XCFramework keeps its
    vendor signature.

Usage: patch_ios_privacy_manifests.py <path/to/Runner.app> [--config <json>]
Exit:  0 done (warnings allowed), 1 bad config, unreadable manifest or failed re-signing.
"""
import argparse
import json
import os
import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path, PurePosixPath

KEY = "NSPrivacyAccessedAPITypes"
DEFAULT_CONFIG = Path(__file__).resolve().parent / "ios_privacy_manifests.json"
CODESIGN = "/usr/bin/codesign"


def _safe_parts(entry):
    path = PurePosixPath(entry)
    if path.is_absolute() or ".." in path.parts:
        return None
    return path.parts


def _allowed_entry(entry):
    parts = _safe_parts(entry)
    if not parts or parts[0] == "Frameworks":
        return False
    return not any(p.endswith(".framework") for p in parts)


def _framework_of(entry):
    """Frameworks/<Name>.framework for a manifest inside one embedded framework, else None."""
    parts = _safe_parts(entry)
    if not parts or len(parts) < 3 or parts[0] != "Frameworks" or not parts[1].endswith(".framework"):
        return None
    if any(p.endswith(".framework") for p in parts[2:]):
        return None
    return f"Frameworks/{parts[1]}"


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


def _strip(app_dir, entry, log):
    """Return 'removed', 'kept' or 'failed'."""
    path = app_dir / entry
    if path.is_symlink():
        log(f"error: refusing {entry}: manifest is a symlink")
        return "failed"
    if not path.is_file():
        log(f"warning: {entry} not found; remove it from the allowlist if the dependency is gone")
        return "kept"
    try:
        data, fmt = _load(path)
    except Exception as exc:
        log(f"error: cannot read {entry}: {exc}")
        return "failed"
    if not isinstance(data, dict):
        log(f"error: {entry}: root is not a dictionary")
        return "failed"
    if KEY not in data:
        return "kept"
    value = data[KEY]
    if value == []:
        del data[KEY]
        _write_atomic(path, data, fmt)
        return "removed"
    if isinstance(value, list):
        log(f"warning: {entry} now declares {len(value)} API type(s); left unchanged, remove it from the allowlist")
    else:
        log(f"warning: {entry}: {KEY} is not an array; left unchanged for the validator to report")
    return "kept"


def patch(app_dir, entries, log=print):
    """Resource bundles outside Frameworks/. Return (removed, failed) counts."""
    removed = failed = 0
    for entry in entries:
        if not _allowed_entry(entry):
            log(f"error: refusing {entry}: only resource bundles outside Frameworks/ may be patched")
            failed += 1
            continue
        result = _strip(app_dir, entry, log)
        removed += result == "removed"
        failed += result == "failed"
    return removed, failed


def patch_frameworks(app_dir, entries, log=print, env=None, run=subprocess.run):
    """Manifests inside embedded frameworks. Return (removed, failed).

    A framework changed in this run is re-signed. Every other listed framework has its signature
    verified and is re-signed if it is broken, so a rerun after a failed signing cannot pass with
    the key already gone and the signature still invalid.
    """
    env = os.environ if env is None else env
    removed = failed = 0
    frameworks, changed = [], set()
    for entry in entries:
        framework = _framework_of(entry)
        if framework is None:
            log(f"error: refusing {entry}: expected a manifest inside Frameworks/<Name>.framework/")
            failed += 1
            continue
        if (app_dir / framework).is_symlink():
            log(f"error: refusing {entry}: {framework} is a symlink")
            failed += 1
            continue
        if framework not in frameworks:
            frameworks.append(framework)
        result = _strip(app_dir, entry, log)
        if result == "removed":
            removed += 1
            changed.add(framework)
        failed += result == "failed"

    identity = env.get("EXPANDED_CODE_SIGN_IDENTITY", "")
    if env.get("CODE_SIGNING_ALLOWED") == "NO" or not identity:
        if changed:
            log(f"note: code signing is off for this build; {', '.join(sorted(changed))} left unsigned")
        return removed, failed

    def codesign(*args):
        proc = run([CODESIGN, *args], capture_output=True, text=True)
        return proc.returncode == 0, (proc.stderr or proc.stdout or "").strip()

    for framework in frameworks:
        target = str(app_dir / framework)
        if not (app_dir / framework).is_dir():
            continue
        if framework not in changed:
            if codesign("--verify", "--strict", target)[0]:
                continue
            log(f"note: {framework} has an invalid signature; signing it again")
        for args in (("--force", "--sign", identity, "--preserve-metadata=identifier,entitlements,flags",
                      "--timestamp=none", target),
                     ("--verify", "--strict", target)):
            ok, detail = codesign(*args)
            if not ok:
                log(f"error: codesign {args[0]} failed for {framework}: {detail}")
                failed += 1
                break
    return removed, failed

def _list(config, key):
    value = config.get(key, [])
    if not isinstance(value, list) or not all(isinstance(e, str) for e in value):
        raise ValueError(f"{key} must be a list of strings")
    return value


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("app", type=Path)
    ap.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    args = ap.parse_args(argv)
    try:
        config = json.loads(args.config.read_text(encoding="utf-8"))
        bundles = _list(config, "strip_empty_accessed_api_types")
        frameworks = _list(config, "strip_empty_in_embedded_frameworks")
    except Exception as exc:
        print(f"error: bad config {args.config}: {exc}")
        return 1
    if not args.app.is_dir():
        print(f"error: app bundle not found: {args.app}")
        return 1
    removed, failed = patch(args.app, bundles)
    fw_removed, fw_failed = patch_frameworks(args.app, frameworks)
    total = len(bundles) + len(frameworks)
    print(f"note: removed empty {KEY} from {removed + fw_removed} of {total} allowlisted manifests")
    return 1 if failed or fw_failed else 0


if __name__ == "__main__":
    sys.exit(main())
