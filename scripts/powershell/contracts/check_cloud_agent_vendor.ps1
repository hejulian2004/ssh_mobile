# Verifies (or with -Sync updates) the read-only ai_agent_core and
# cloud_agent.proto mirrors inside cloud_agent/{ai_agent_core_vendor,protocol_vendor}
# against ssh_mobile's canonical packages/core/ai_agent_core and protocol/ paths.
[CmdletBinding()]
param(
  [switch]$Sync,
  [string]$CloudAgentDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
if (-not $CloudAgentDir) {
  $CloudAgentDir = Join-Path $repoRoot 'cloud_agent'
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
cloud_agent_dir = Path(sys.argv[2]).resolve()
sync_mode = sys.argv[3] == "1"
ignored_dirs = {".dart_tool", "build", "coverage", "__pycache__"}
ignored_names = {".DS_Store"}


def sha256_file(path: Path) -> str:
    """Returns the lowercase hex SHA-256 digest of a file."""
    return hashlib.sha256(path.read_bytes()).hexdigest()


def collect_ai_agent_core() -> list[tuple[str, str, Path]]:
    """Lists all canonical source/config/test files under packages/core/ai_agent_core."""
    src_root = repo_root / "packages" / "core" / "ai_agent_core"
    entries: list[tuple[str, str, Path]] = []
    for item in sorted(src_root.rglob("*")):
        if not item.is_file():
            continue
        rel_parts = item.relative_to(src_root).parts
        if any(part in ignored_dirs for part in rel_parts) or item.name in ignored_names:
            continue
        rel = item.relative_to(src_root).as_posix()
        entries.append((rel, f"packages/core/ai_agent_core/{rel}", item))
    return sorted(entries, key=lambda entry: entry[0])


def collect_cloud_agent_proto() -> list[tuple[str, str, Path]]:
    """Lists the canonical Cloud Agent V1 protobuf schema."""
    rel = "v1/cloud_agent.proto"
    source_rel = "protocol/proto/cloud_agent/v1/cloud_agent.proto"
    return [(rel, source_rel, repo_root / source_rel)]


groups = [
    ("ai_agent_core_vendor", collect_ai_agent_core()),
    ("protocol_vendor/cloud_agent", collect_cloud_agent_proto()),
]

if sync_mode:
    source_commit = subprocess.check_output(
        ["git", "-C", str(repo_root), "rev-parse", "HEAD"], text=True
    ).strip()
    for rel_vendor, entries in groups:
        vendor_dir = cloud_agent_dir / rel_vendor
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
total_files = 0
for rel_vendor, entries in groups:
    total_files += len(entries)
    vendor_dir = cloud_agent_dir / rel_vendor
    manifest_path = vendor_dir / "SOURCE_MANIFEST.json"
    if not manifest_path.is_file():
        errors.append(
            f"Missing {manifest_path}; ensure the cloud_agent submodule is initialized."
        )
        continue
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest_files = {item["path"]: item for item in manifest.get("files", [])}
    expected_paths = {rel for rel, _, _ in entries}
    actual_paths = {
        p.relative_to(vendor_dir).as_posix()
        for p in vendor_dir.rglob("*")
        if p.is_file()
        and p != manifest_path
        and not any(part in ignored_dirs for part in p.relative_to(vendor_dir).parts)
        and p.name not in ignored_names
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
        "Run scripts/powershell/contracts/check_cloud_agent_vendor.ps1 -Sync to refresh the vendor mirrors.",
        file=sys.stderr,
    )
    raise SystemExit(1)

print(
    f"cloud_agent/{{ai_agent_core_vendor,protocol_vendor/cloud_agent}} parity OK ({total_files} files)."
)
'@

$python = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
$pythonScript | & $python - $repoRoot $CloudAgentDir $syncFlag
if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}
