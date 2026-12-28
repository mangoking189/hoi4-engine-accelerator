[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$GameDir
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$gameRoot = (Resolve-Path -LiteralPath $GameDir).Path
$pluginDir = Join-Path $gameRoot "plugins"
$manifestPath = Join-Path $pluginDir "hoi4-engine-accelerator-manifest.json"
if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw "Install manifest not found. Nothing was changed."
}

$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$backupDir = $null
if ($manifest.backupRelativePath) {
    $backupDir = Join-Path $gameRoot $manifest.backupRelativePath
}

foreach ($name in @("hoi4_perf_accel.dll", "hoi4_perf_accel.ini")) {
    $target = Join-Path $pluginDir $name
    $backup = if ($backupDir) { Join-Path $backupDir $name } else { $null }
    if ($backup -and (Test-Path -LiteralPath $backup)) {
        Copy-Item -LiteralPath $backup -Destination $target -Force
    } elseif (Test-Path -LiteralPath $target) {
        Remove-Item -LiteralPath $target -Force
    }
}

if ($manifest.ownsVersionDll) {
    $proxyPath = Join-Path $gameRoot "version.dll"
    if (Test-Path -LiteralPath $proxyPath) {
        $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $proxyPath).Hash.ToLowerInvariant()
        if ($actualHash -eq $manifest.versionDllSha256) {
            Remove-Item -LiteralPath $proxyPath -Force
        } else {
            Write-Warning "version.dll changed since installation; it was preserved."
        }
    }
}

Remove-Item -LiteralPath $manifestPath -Force
Write-Host "HOI4 Engine Accelerator files removed. Files backed up by the installer were restored."
