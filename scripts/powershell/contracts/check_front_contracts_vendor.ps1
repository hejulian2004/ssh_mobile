# Verifies (or with -Sync updates) the read-only telemetry contract mirror
# inside front/contracts_vendor/telemetry against ssh_mobile's canonical
# contracts/telemetry/ directory.
[CmdletBinding()]
param(
  [switch]$Sync,
  [string]$FrontDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
if (-not $FrontDir) {
  $FrontDir = Join-Path $repoRoot 'front'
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
front_dir = Path(sys.argv[2]).resolve()
sync_mode = sys.argv[3] == "1"

vendor_dir = front_dir / "contracts_vendor" / "telemetry"
manifest_path = vendor_dir / "SOURCE_MANIFEST.json"
expected_files = [
    ("policy.schema.json", "contracts/telemetry/policy.schema.json"),
]


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


if sync_mode:
    if vendor_dir.exists():
        shutil.rmtree(vendor_dir)
    vendor_dir.mkdir(parents=True, exist_ok=True)
    files = []
    for rel, source_rel in expected_files:
        src = repo_root / source_rel
        if not src.is_file():
            raise SystemExit(f"Missing canonical contract: {src}")
        dst = vendor_dir / rel
        shutil.copy2(src, dst)
        files.append({"path": rel, "source_path": source_rel, "sha256": sha256_file(dst)})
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
    print(f"Synced {len(files)} front contract vendor file(s) into {vendor_dir}")
    raise SystemExit(0)

if not manifest_path.is_file():
    raise SystemExit(
        f"Missing {manifest_path}; ensure the front submodule is initialized."
    )

manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
manifest_files = {item["path"]: item for item in manifest.get("files", [])}
expected_paths = {rel for rel, _ in expected_files}
actual_paths = {
    p.relative_to(vendor_dir).as_posix()
    for p in vendor_dir.rglob("*")
    if p.is_file() and p != manifest_path
}

errors: list[str] = []
if actual_paths != expected_paths:
    errors.append(f"Vendored file mismatch: expected={sorted(expected_paths)} actual={sorted(actual_paths)}")
if set(manifest_files.keys()) != expected_paths:
    errors.append("SOURCE_MANIFEST.json file list does not match canonical contracts/telemetry/ sources.")

for rel, source_rel in expected_files:
    src = repo_root / source_rel
    dst = vendor_dir / rel
    if not src.is_file() or not dst.is_file():
        errors.append(f"Missing canonical or vendored file for {rel}")
        continue
    src_hash = sha256_file(src)
    dst_hash = sha256_file(dst)
    if src_hash != dst_hash:
        errors.append(f"Content drift on {rel}: canonical={src_hash} vendor={dst_hash}")
    meta = manifest_files.get(rel)
    if meta and meta.get("source_path") != source_rel:
        errors.append(f"Manifest source_path mismatch for {rel}")
    if meta and meta.get("sha256") != dst_hash:
        errors.append(f"Manifest sha256 mismatch for {rel}")

if errors:
    for error in errors:
        print(f"ERROR: {error}", file=sys.stderr)
    print(
        "Run scripts/powershell/contracts/check_front_contracts_vendor.ps1 -Sync to refresh the vendor mirror.",
        file=sys.stderr,
    )
    raise SystemExit(1)

print(f"front/contracts_vendor/telemetry parity OK ({len(expected_files)} file(s)).")
'@

$python = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
$pythonScript | & $python - $repoRoot $FrontDir $syncFlag
if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}
