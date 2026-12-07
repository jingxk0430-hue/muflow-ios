#!/usr/bin/env python3
"""Replace only the add-on in an operator-supplied Infuse IPA. Never sign/install."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import zipfile


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", type=Path, required=True)
    parser.add_argument("--base-sha256", required=True)
    parser.add_argument("--dylib", type=Path, required=True)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--build-url", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    repository = Path(__file__).resolve().parents[3]
    current_commit = subprocess.check_output(["git", "-C", str(repository), "rev-parse", "HEAD"], text=True).strip()
    assert current_commit == args.commit, "Build is no longer the unified production HEAD; rebuild before packaging"
    subprocess.run(["git", "-C", str(repository), "diff", "--quiet"], check=True)
    subprocess.run(["git", "-C", str(repository), "diff", "--cached", "--quiet"], check=True)
    assert not args.output.exists(), "Output already exists"
    assert sha(args.base.read_bytes()) == args.base_sha256, "Production IPA baseline changed"
    dylib = args.dylib.read_bytes()
    assert struct.unpack_from("<II", dylib) == (0xFEEDFACF, 0x100000C), "Expected ARM64 Mach-O"
    assert b"0.4.3" in dylib or "0.4.3".encode("utf-16-le") in dylib, "Wrong add-on version"
    member = "Payload/infuse.app/InfuseDanmaku.dylib"
    args.output.parent.mkdir(parents=True, exist_ok=True)
    partial = args.output.with_suffix(".ipa.partial")
    assert not partial.exists(), "Partial output already exists"
    try:
        with zipfile.ZipFile(args.base) as source, zipfile.ZipFile(partial, "w") as output:
            assert len(source.namelist()) == len(set(source.namelist())) and member in source.namelist()
            for entry in source.infolist():
                output.writestr(entry, dylib if entry.filename == member else source.read(entry.filename))
        with zipfile.ZipFile(args.base) as source, zipfile.ZipFile(partial) as output:
            assert output.testzip() is None and source.namelist() == output.namelist()
            changed = [name for name in source.namelist() if sha(source.read(name)) != sha(output.read(name))]
            assert changed == [member], "Unexpected host/resource changes"
            info = plistlib.loads(output.read("Payload/infuse.app/Info.plist"))
            assert info["CFBundleIdentifier"] == "com.muflow.infusedanmaku"
            assert info["CFBundleShortVersionString"] == "8.5.1"
            host_sha = sha(output.read("Payload/infuse.app/" + info["CFBundleExecutable"]))
        partial.replace(args.output)
        manifest = {
            "addon_version": "0.4.3", "host_version": info["CFBundleShortVersionString"],
            "bundle_id": info["CFBundleIdentifier"], "commit": args.commit, "build_url": args.build_url,
            "base_sha256": args.base_sha256, "ipa": str(args.output.resolve()),
            "ipa_sha256": sha(args.output.read_bytes()), "addon_sha256": sha(dylib), "host_sha256": host_sha,
            "changed_members": changed, "zip_crc_validation": "passed", "host_and_resources_unchanged": True,
            "frontend_resources": "native add-on; original host resources preserved",
            "credentials_bundled": False, "signed": False, "installed": False,
            "real_infuse_metadata_verified": False, "real_device_acceptance": False,
        }
        args.output.with_suffix(".json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
        print(json.dumps(manifest, ensure_ascii=False, indent=2))
    finally:
        if partial.exists():
            partial.unlink()


if __name__ == "__main__":
    main()
