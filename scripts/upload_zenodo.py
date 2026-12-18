#!/usr/bin/env python3
"""Upload the staged SeqBench v0.6.0 Zenodo bundle using the Zenodo Deposit API v1.

Safety defaults:
  - Reads Personal Access Token from environment variable `ZENODO_TOKEN` (never hardcoded).
  - Defaults to `--sandbox` (https://sandbox.zenodo.org) unless `--production` is explicitly passed.
  - Supports `--dry-run` to validate metadata, file list, and dual checksums without network traffic.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import urllib.request
from pathlib import Path

DEFAULT_BUNDLE = Path("/Users/lixiang/Work/02_software/03_macos_tools/MacVector/release_artifacts/zenodo_v0.6.0")


def verify_checksums(bundle_dir: Path) -> list[Path]:
    manifest = bundle_dir / "CHECKSUMS_MD5_SHA256.txt"
    if not manifest.exists():
        raise FileNotFoundError(f"Checksum manifest not found: {manifest}")
    verified: list[Path] = []
    for line in manifest.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        rel, sz_s, exp_md5, exp_sha = line.split("\t")
        p = bundle_dir / rel
        if not p.exists():
            raise FileNotFoundError(f"Missing bundle file: {p}")
        data = p.read_bytes()
        if len(data) != int(sz_s):
            raise RuntimeError(f"Size mismatch for {rel}: {len(data)} != {sz_s}")
        if hashlib.md5(data).hexdigest() != exp_md5 or hashlib.sha256(data).hexdigest() != exp_sha:
            raise RuntimeError(f"Dual-hash mismatch for {rel}")
        verified.append(p)
    return verified


def main() -> None:
    parser = argparse.ArgumentParser(description="Upload SeqBench Zenodo bundle.")
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--production", action="store_true", help="Upload to live zenodo.org (default: sandbox.zenodo.org)")
    parser.add_argument("--dry-run", action="store_true", help="Verify metadata and dual checksums without uploading")
    args = parser.parse_args()

    bundle_dir: Path = args.bundle.resolve()
    meta_path = bundle_dir / "zenodo.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    verified_files = verify_checksums(bundle_dir)
    print(f"Verified {len(verified_files)} files (MD5 + SHA-256 100% match) in {bundle_dir}")

    base_url = "https://zenodo.org/api" if args.production else "https://sandbox.zenodo.org/api"
    print(f"Target endpoint: {base_url}/deposit/depositions")
    print(f"Title: {meta['metadata']['title']}")

    if args.dry_run:
        print("DRY-RUN OK: ready for upload (no network requests sent).")
        return

    token = os.environ.get("ZENODO_TOKEN", "").strip()
    if not token:
        print("ERROR: Set ZENODO_TOKEN environment variable before uploading.", file=sys.stderr)
        sys.exit(1)

    headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
    req = urllib.request.Request(
        f"{base_url}/deposit/depositions",
        data=json.dumps(meta).encode("utf-8"),
        headers=headers,
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        dep = json.loads(resp.read().decode("utf-8"))
    dep_id = dep["id"]
    bucket_url = dep["links"]["bucket"]
    print(f"Created Zenodo draft deposition ID: {dep_id}")

    for p in verified_files:
        rel_flat = p.relative_to(bundle_dir).as_posix().replace("/", "__")
        put_req = urllib.request.Request(
            f"{bucket_url}/{rel_flat}",
            data=p.read_bytes(),
            headers={"Authorization": f"Bearer {token}", "Content-Type": "application/octet-stream"},
            method="PUT",
        )
        with urllib.request.urlopen(put_req, timeout=180) as r:
            r.read()
        print(f"  Uploaded {rel_flat}")

    print(f"Draft ready for review in browser: {dep['links']['html']}")


if __name__ == "__main__":
    main()
