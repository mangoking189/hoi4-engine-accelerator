[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$GameDir,
    [ValidateSet("fast", "safe")]
    [string]$Profile = "fast"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$gameRoot = (Resolve-Path -LiteralPath $GameDir).Path
if (-not (Test-Path -LiteralPath (Join-Path $gameRoot "hoi4.exe"))) {
    throw "hoi4.exe was not found in '$gameRoot'. Pass the actual Hearts of Iron IV game folder."
}

$packageRoot = $PSScriptRoot
$sourcePlugin = Join-Path $packageRoot "plugins\hoi4_perf_accel.dll"
$sourceIni = Join-Path $packageRoot "profiles\$Profile.ini"
$sourceProxy = Join-Path $packageRoot "version.dll"
foreach ($path in @($sourcePlugin, $sourceIni, $sourceProxy)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Package file is missing: $path. Extract the complete build ZIP before installing."
    }
}

$pluginDir = Join-Path $gameRoot "plugins"
New-Item -ItemType Directory -Force -Path $pluginDir | Out-Null

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backupRoot = Join-Path $pluginDir ".hoi4-engine-accelerator-backups\$stamp"
$backupRelative = $null
$filesToInstall = @("hoi4_perf_accel.dll", "hoi4_perf_accel.ini")
$hadExistingFiles = $false
foreach ($name in $filesToInstall) {
    if (Test-Path -LiteralPath (Join-Path $pluginDir $name)) {
        $hadExistingFiles = $true
        break
    }
}
if ($hadExistingFiles) {
    New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
    $backupRelative = Join-Path "plugins\.hoi4-engine-accelerator-backups" $stamp
    foreach ($name in $filesToInstall) {
        $target = Join-Path $pluginDir $name
        if (Test-Path -LiteralPath $target) {
            Copy-Item -LiteralPath $target -Destination (Join-Path $backupRoot $name) -Force
        }
    }
}

Copy-Item -LiteralPath $sourcePlugin -Destination (Join-Path $pluginDir "hoi4_perf_accel.dll") -Force
Copy-Item -LiteralPath $sourceIni -Destination (Join-Path $pluginDir "hoi4_perf_accel.ini") -Force

$proxyPath = Join-Path $gameRoot "version.dll"
$ownsProxy = $false
$proxyHash = $null
if (Test-Path -LiteralPath $proxyPath) {
    Write-Warning "An existing version.dll was found and has been left untouched. The existing loader must support loading plugins\hoi4_perf_accel.dll."
} else {
    Copy-Item -LiteralPath $sourceProxy -Destination $proxyPath
    $ownsProxy = $true
    $proxyHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $proxyPath).Hash.ToLowerInvariant()
}

$manifest = [ordered]@{
    format = 1
    installedAtUtc = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ")
    profile = $Profile
    ownsVersionDll = $ownsProxy
    versionDllSha256 = $proxyHash
    backupRelativePath = $backupRelative
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $pluginDir "hoi4-engine-accelerator-manifest.json") -Encoding utf8

Write-Host "Installed the HOI4 Engine Accelerator ($Profile profile) into:"
Write-Host "  $gameRoot"
Write-Host "Existing version.dll was not overwritten."
Write-Host "Check plugins\hoi4_perf_accel.log after launching the game."
