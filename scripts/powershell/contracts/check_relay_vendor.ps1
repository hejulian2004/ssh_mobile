# Verifies (or with -Sync updates) the read-only telemetry contract and
# Relay V2 protocol mirrors inside relay/{contracts_vendor,protocol_vendor}
# against ssh_mobile's canonical contracts/ and protocol/ directories.
[CmdletBinding()]
param(
  [switch]$Sync,
  [string]$RelayDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
if (-not $RelayDir) {
  $RelayDir = Join-Path $repoRoot 'relay'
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
relay_dir = Path(sys.argv[2]).resolve()
sync_mode = sys.argv[3] == "1"


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def collect_relay_v2() -> list[tuple[str, str, Path]]:
    proto_src = repo_root / "protocol" / "proto" / "relay" / "v2" / "relay_v2.proto"
    testdata_src = repo_root / "protocol" / "relay_v2_testdata"
    entries: list[tuple[str, str, Path]] = [
        ("relay_v2.proto", "protocol/proto/relay/v2/relay_v2.proto", proto_src)
    ]
    for item in sorted(testdata_src.iterdir()):
        if item.is_file():
            rel = f"relay_v2_testdata/{item.name}"
            entries.append((rel, f"protocol/{rel}", item))
    return sorted(entries, key=lambda item: item[0])


def collect_telemetry() -> list[tuple[str, str, Path]]:
    names = [
        "auth_proof_vectors.json",
        "enroll_vectors.json",
        "error_codes.json",
        "events.json",
        "policy.schema.json",
    ]
    return [
        (name, f"contracts/telemetry/{name}", repo_root / "contracts" / "telemetry" / name)
        for name in names
    ]


groups = [
    ("contracts_vendor/telemetry", collect_telemetry()),
    ("protocol_vendor/relay_v2", collect_relay_v2()),
]

if sync_mode:
    source_commit = subprocess.check_output(
        ["git", "-C", str(repo_root), "rev-parse", "HEAD"], text=True
    ).strip()
    for rel_vendor, entries in groups:
        vendor_dir = relay_dir / rel_vendor
        if vendor_dir.exists():
            shutil.rmtree(vendor_dir)
        vendor_dir.mkdir(parents=True, exist_ok=True)
        files = []
        for rel, source_rel, src_path in entries:
            if not src_path.is_file():
                raise SystemExit(f"Missing canonical file: {src_path}")
            dst_path = vendor_dir / rel
            dst_path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_path, dst_path)
            files.append({
                "path": rel,
                "source_path": source_rel,
                "sha256": sha256_file(dst_path),
            })
        manifest = {
            "schema_version": 1,
            "source_repo": "https://github.com/hejulian2004/ssh_mobile",
            "source_commit": source_commit,
            "files": files,
        }
        (vendor_dir / "SOURCE_MANIFEST.json").write_text(
            json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
        )
        print(f"Synced {len(files)} file(s) into {vendor_dir}")
    raise SystemExit(0)

errors: list[str] = []
for rel_vendor, entries in groups:
    vendor_dir = relay_dir / rel_vendor
    manifest_path = vendor_dir / "SOURCE_MANIFEST.json"
    if not manifest_path.is_file():
        errors.append(f"Missing {manifest_path}; ensure the relay submodule is initialized.")
        continue
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest_files = {item["path"]: item for item in manifest.get("files", [])}
    expected_paths = {rel for rel, _, _ in entries}
    actual_paths = {
        p.relative_to(vendor_dir).as_posix()
        for p in vendor_dir.rglob("*")
        if p.is_file() and p != manifest_path
    }
    if actual_paths != expected_paths:
        errors.append(
            f"{rel_vendor}: file mismatch expected={sorted(expected_paths)} actual={sorted(actual_paths)}"
        )
    if set(manifest_files.keys()) != expected_paths:
        errors.append(f"{rel_vendor}: SOURCE_MANIFEST.json file list mismatch.")
    for rel, source_rel, src_path in entries:
        dst_path = vendor_dir / rel
        if not src_path.is_file() or not dst_path.is_file():
            errors.append(f"{rel_vendor}: missing canonical or vendored file for {rel}")
            continue
        src_hash = sha256_file(src_path)
        dst_hash = sha256_file(dst_path)
        if src_hash != dst_hash:
            errors.append(f"{rel_vendor}: content drift on {rel}")
        meta = manifest_files.get(rel)
        if meta and meta.get("source_path") != source_rel:
            errors.append(f"{rel_vendor}: manifest source_path mismatch for {rel}")
        if meta and meta.get("sha256") != dst_hash:
            errors.append(f"{rel_vendor}: manifest sha256 mismatch for {rel}")

if errors:
    for error in errors:
        print(f"ERROR: {error}", file=sys.stderr)
    print(
        "Run scripts/powershell/contracts/check_relay_vendor.ps1 -Sync to refresh the vendor mirrors.",
        file=sys.stderr,
    )
    raise SystemExit(1)

print("relay/{contracts_vendor/telemetry,protocol_vendor/relay_v2} parity OK (32 files).")
'@

$python = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
$pythonScript | & $python - $repoRoot $RelayDir $syncFlag
if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}
