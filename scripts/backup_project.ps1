<#
.SYNOPSIS
Creates a timestamped backup of the AuditLens codebase, git diff, PostgreSQL database, and AWS S3 key manifest
outside the repository at e:\OFFICE_PROJECTS\Audit_Lens_Latest\backups\<YYYYMMDD_HHMMSS>\.

.USAGE
  Full backup (Code + PostgreSQL + S3):
    powershell -ExecutionPolicy Bypass -File .\scripts\backup_project.ps1
  Code-only snapshot:
    powershell -ExecutionPolicy Bypass -File .\scripts\backup_project.ps1 -SkipDb -SkipS3
#>
param(
    [switch]$SkipDb,
    [switch]$SkipS3,
    [string]$Label = "snapshot"
)

$ErrorActionPreference = "Stop"

$RepoRoot   = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Workspace  = Split-Path $RepoRoot -Parent
$Timestamp  = Get-Date -Format "yyyyMMdd_HHmmss"
$SafeLabel  = ($Label -replace '[^A-Za-z0-9_-]', '_')
$BackupDir  = Join-Path $Workspace "backups\${Timestamp}_${SafeLabel}"
$BackendDir = Join-Path $RepoRoot "backend"
$PyExe      = Join-Path $BackendDir ".venv\Scripts\python.exe"
if (-not (Test-Path $PyExe)) { $PyExe = "python" }

New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
Write-Host "Backup directory: $BackupDir"

# 1. Git state & uncommitted diff
try {
    git -C $RepoRoot status --short | Out-File -FilePath (Join-Path $BackupDir "git_status.txt") -Encoding utf8
    git -C $RepoRoot diff          | Out-File -FilePath (Join-Path $BackupDir "git_diff.patch") -Encoding utf8
    Write-Host "[OK] Saved git_status.txt and git_diff.patch"
} catch {
    Write-Warning "Git snapshot skipped: $_"
}

# 2. Codebase archive (excluding heavy generated folders)
$ZipPath = Join-Path $BackupDir "auditlens_code.zip"
$ZipScript = @"
import os, pathlib, zipfile
repo = pathlib.Path(r'$RepoRoot')
out  = pathlib.Path(r'$ZipPath')
skip = {'.git', '.venv', 'node_modules', '__pycache__', '.pytest_cache', 'dist'}
count = 0
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(repo):
        dirs[:] = [d for d in dirs if d not in skip]
        for fn in files:
            p = pathlib.Path(root) / fn
            zf.write(p, p.relative_to(repo))
            count += 1
print(f'Archived {count} project files -> {out}')
"@
$ZipScript | & $PyExe -

# 3. PostgreSQL backup via pg_dump (-Fc)
if (-not $SkipDb) {
    $PgDump = Get-Command pg_dump -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
    if (-not $PgDump) {
        $FallbackPg = "C:\Program Files\PostgreSQL\18\bin\pg_dump.exe"
        if (Test-Path $FallbackPg) { $PgDump = $FallbackPg }
    }
    $EnvPath = Join-Path $BackendDir ".env"
    if (-not $PgDump) {
        Write-Warning "pg_dump not found; skipping database backup."
    } elseif (-not (Test-Path $EnvPath)) {
        Write-Warning "backend\.env not found; skipping database backup."
    } else {
        $DbLine = Get-Content $EnvPath | Where-Object { $_ -match '^\s*DATABASE_URL\s*=' } | Select-Object -First 1
        if ($DbLine) {
            $DbUrl = ($DbLine -split '=', 2)[1].Trim().Trim('"').Trim("'")
            $DumpFile = Join-Path $BackupDir "auditlens_db.dump"
            & $PgDump $DbUrl -Fc -f $DumpFile
            if ($LASTEXITCODE -eq 0) {
                Write-Host "[OK] Database backup written -> $DumpFile"
            } else {
                Write-Warning "pg_dump exited with code $LASTEXITCODE"
            }
        } else {
            Write-Warning "DATABASE_URL missing in backend\.env; skipping database backup."
        }
    }
}

# 4. AWS S3 inventory manifest
if (-not $SkipS3) {
    $ManifestFile = Join-Path $BackupDir "s3_inventory.txt"
    Push-Location $BackendDir
    try {
        @"
from app.core.storage import s3
lines = [f"{k}\t{sz}" for k, sz in s3.files("AuditLens/")]
open(r"$ManifestFile", "w", encoding="utf-8").write("\n".join(lines) + ("\n" if lines else ""))
print(f"[OK] S3 inventory ({len(lines)} entries) -> $ManifestFile")
"@ | & $PyExe -
    } catch {
        Write-Warning "S3 inventory failed: $_"
    } finally {
        Pop-Location
    }
}

Write-Host "Backup finished at $BackupDir"
