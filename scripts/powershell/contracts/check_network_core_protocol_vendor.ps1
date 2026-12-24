# Verifies (or with -Sync updates) the read-only Relay V2 protocol mirror
# inside native/network_core/protocol_vendor/relay_v2 against ssh_mobile's
# canonical protocol/ directory.
[CmdletBinding()]
param(
  [switch]$Sync,
  [string]$SdkDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
if (-not $SdkDir) {
  $SdkDir = Join-Path $repoRoot 'native\network_core'
}
$syncFlag = if ($Sync) { '1' } else { '0' }

$pythonScript = @'
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

repo_root = Path(sys.argv[1]).resolve()
sdk_dir = Path(sys.argv[2]).resolve()
sync_mode = sys.argv[3] == "1"

vendor_dir = sdk_dir / "protocol_vendor" / "relay_v2"
manifest_path = vendor_dir / "SOURCE_MANIFEST.json"
proto_src = repo_root / "protocol" / "proto" / "relay" / "v2" / "relay_v2.proto"
testdata_src = repo_root / "protocol" / "relay_v2_testdata"


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def collect_expected_sources() -> list[tuple[str, str, Path]]:
    if not proto_src.is_file():
        raise SystemExit(f"Missing canonical proto: {proto_src}")
    if not testdata_src.is_dir():
        raise SystemExit(f"Missing canonical testdata dir: {testdata_src}")
    entries: list[tuple[str, str, Path]] = [
        ("relay_v2.proto", "protocol/proto/relay/v2/relay_v2.proto", proto_src)
    ]
    for item in sorted(testdata_src.iterdir()):
        if item.is_file():
            rel = f"relay_v2_testdata/{item.name}"
            entries.append((rel, f"protocol/{rel}", item))
    return sorted(entries, key=lambda item: item[0])


expected_entries = collect_expected_sources()

if sync_mode:
    if vendor_dir.exists():
        shutil.rmtree(vendor_dir)
    (vendor_dir / "relay_v2_testdata").mkdir(parents=True, exist_ok=True)
    files = []
    for rel, source_rel, src_path in expected_entries:
        dst_path = vendor_dir / rel
        dst_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_path, dst_path)
        files.append({
            "path": rel,
            "source_path": source_rel,
            "sha256": sha256_file(dst_path),
        })
    source_commit = subprocess.check_output(
        ["git", "-C", str(repo_root), "rev-parse", "HEAD"], text=True
    ).strip()
    manifest = {
        "schema_version": 1,
        "source_repo": "https://github.com/hejulian2004/ssh_mobile",
        "source_commit": source_commit,
        "files": files,
    }
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Synced {len(files)} relay_v2 protocol vendor files into {vendor_dir}")
    raise SystemExit(0)

if not manifest_path.is_file():
    raise SystemExit(
        f"Missing {manifest_path}; ensure the native/network_core submodule is initialized."
    )

manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
manifest_files = {item["path"]: item for item in manifest.get("files", [])}
expected_paths = {rel for rel, _, _ in expected_entries}
actual_paths = {
    p.relative_to(vendor_dir).as_posix()
    for p in vendor_dir.rglob("*")
    if p.is_file() and p != manifest_path
}

errors: list[str] = []
if actual_paths != expected_paths:
    missing = sorted(expected_paths - actual_paths)
    extra = sorted(actual_paths - expected_paths)
    if missing:
        errors.append(f"Missing vendored files: {missing}")
    if extra:
        errors.append(f"Unexpected vendored files: {extra}")

if set(manifest_files.keys()) != expected_paths:
    errors.append("SOURCE_MANIFEST.json file list does not match canonical protocol/ sources.")

for rel, source_rel, src_path in expected_entries:
    dst_path = vendor_dir / rel
    if not dst_path.is_file():
        continue
    src_hash = sha256_file(src_path)
    dst_hash = sha256_file(dst_path)
    if src_hash != dst_hash:
        errors.append(f"Content drift on {rel}: canonical={src_hash} vendor={dst_hash}")
    meta = manifest_files.get(rel)
    if meta is None:
        continue
    if meta.get("source_path") != source_rel:
        errors.append(f"Manifest source_path mismatch for {rel}: {meta.get('source_path')} != {source_rel}")
    if meta.get("sha256") != dst_hash:
        errors.append(f"Manifest sha256 mismatch for {rel}: {meta.get('sha256')} != {dst_hash}")

if errors:
    for error in errors:
        print(f"ERROR: {error}", file=sys.stderr)
    print(
        "Run scripts/powershell/contracts/check_network_core_protocol_vendor.ps1 -Sync to refresh the vendor mirror.",
        file=sys.stderr,
    )
    raise SystemExit(1)

print(f"protocol_vendor/relay_v2 parity OK ({len(expected_entries)} files).")
'@

$python = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
$pythonScript | & $python - $repoRoot $SdkDir $syncFlag
if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}
