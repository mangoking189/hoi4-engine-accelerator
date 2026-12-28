[CmdletBinding()]
param(
    [string]$PackageDir = (Join-Path $PSScriptRoot "..\dist\HOI4-Engine-Accelerator")
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$packageRoot = (Resolve-Path -LiteralPath $PackageDir).Path
$installer = Join-Path $packageRoot "install.ps1"
$uninstaller = Join-Path $packageRoot "uninstall.ps1"
foreach ($path in @($installer, $uninstaller, (Join-Path $packageRoot "version.dll"),
                    (Join-Path $packageRoot "plugins\hoi4_perf_accel.dll"),
                    (Join-Path $packageRoot "profiles\fast.ini"),
                    (Join-Path $packageRoot "profiles\safe.ini"))) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Installer test package is incomplete: $path"
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

function Get-Sha256 {
    param([string]$Path)
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("hoi4-engine-accelerator-installer-test-" + [guid]::NewGuid().ToString("N"))
$gameWithProxy = Join-Path $testRoot "existing-proxy"
$gameWithoutProxy = Join-Path $testRoot "new-proxy"
New-Item -ItemType Directory -Force -Path $gameWithProxy, $gameWithoutProxy | Out-Null

try {
    # Scenario A: preserve an existing third-party version.dll and restore files
    # that were already present in the game's plugins folder.
    Set-Content -LiteralPath (Join-Path $gameWithProxy "hoi4.exe") -Value "test executable" -NoNewline
    Set-Content -LiteralPath (Join-Path $gameWithProxy "version.dll") -Value "third-party loader" -NoNewline
    $existingPlugins = Join-Path $gameWithProxy "plugins"
    New-Item -ItemType Directory -Force -Path $existingPlugins | Out-Null
    Set-Content -LiteralPath (Join-Path $existingPlugins "hoi4_perf_accel.dll") -Value "previous plugin" -NoNewline
    Set-Content -LiteralPath (Join-Path $existingPlugins "hoi4_perf_accel.ini") -Value "previous config" -NoNewline

    & $installer -GameDir $gameWithProxy -Profile fast
    Assert-True ((Get-Content -LiteralPath (Join-Path $gameWithProxy "version.dll") -Raw) -eq "third-party loader") "existing version.dll must not be overwritten"
    Assert-True ((Get-Sha256 (Join-Path $existingPlugins "hoi4_perf_accel.dll")) -eq (Get-Sha256 (Join-Path $packageRoot "plugins\hoi4_perf_accel.dll"))) "plugin DLL must be installed"
    Assert-True ((Get-Sha256 (Join-Path $existingPlugins "hoi4_perf_accel.ini")) -eq (Get-Sha256 (Join-Path $packageRoot "profiles\fast.ini"))) "selected profile must be installed"

    & $uninstaller -GameDir $gameWithProxy
    Assert-True ((Get-Content -LiteralPath (Join-Path $gameWithProxy "version.dll") -Raw) -eq "third-party loader") "uninstall must preserve third-party version.dll"
    Assert-True ((Get-Content -LiteralPath (Join-Path $existingPlugins "hoi4_perf_accel.dll") -Raw) -eq "previous plugin") "uninstall must restore the prior plugin DLL"
    Assert-True ((Get-Content -LiteralPath (Join-Path $existingPlugins "hoi4_perf_accel.ini") -Raw) -eq "previous config") "uninstall must restore the prior INI"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $existingPlugins "hoi4-engine-accelerator-manifest.json"))) "uninstall must remove its manifest"

    # Scenario B: install and then remove the proxy when this installer owns it.
    Set-Content -LiteralPath (Join-Path $gameWithoutProxy "hoi4.exe") -Value "test executable" -NoNewline
    & $installer -GameDir $gameWithoutProxy -Profile safe
    Assert-True ((Get-Sha256 (Join-Path $gameWithoutProxy "version.dll")) -eq (Get-Sha256 (Join-Path $packageRoot "version.dll"))) "installer must copy its proxy when no proxy exists"
    $newPlugins = Join-Path $gameWithoutProxy "plugins"
    Assert-True ((Get-Sha256 (Join-Path $newPlugins "hoi4_perf_accel.ini")) -eq (Get-Sha256 (Join-Path $packageRoot "profiles\safe.ini"))) "safe profile must be selected correctly"

    & $uninstaller -GameDir $gameWithoutProxy
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $gameWithoutProxy "version.dll"))) "uninstall must remove the proxy it owns"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $newPlugins "hoi4_perf_accel.dll"))) "uninstall must remove the plugin DLL it installed"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $newPlugins "hoi4_perf_accel.ini"))) "uninstall must remove the INI it installed"

    Write-Host "[PASS] Existing proxy preservation and plugin/config restore"
    Write-Host "[PASS] Owned proxy install and reversible uninstall"
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
