[CmdletBinding()]
param(
    [ValidateSet("fast", "safe")]
    [string]$Profile = "fast",
    [switch]$SkipSubmoduleUpdate
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Arguments
    )
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed with exit code $LASTEXITCODE."
    }
}

function Get-IniKeys {
    param([Parameter(Mandatory = $true)][string]$Path)
    $keys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^\s*([A-Za-z0-9_]+)\s*=') {
            [void]$keys.Add($Matches[1])
        }
    }
    return $keys
}

function Assert-ProfileMatchesUpstream {
    param(
        [string]$UpstreamIni,
        [string]$ProfileIni
    )

    $upstreamSections = @{}
    $currentSection = ""
    foreach ($line in Get-Content -LiteralPath $UpstreamIni) {
        if ($line -match '^\s*\[([^\]]+)\]') {
            $currentSection = $Matches[1]
            $upstreamSections[$currentSection] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        } elseif ($currentSection -and $line -match '^\s*([A-Za-z0-9_]+)\s*=') {
            [void]$upstreamSections[$currentSection].Add($Matches[1])
        }
    }

    $profileSections = @{}
    $currentSection = ""
    foreach ($line in Get-Content -LiteralPath $ProfileIni) {
        if ($line -match '^\s*\[([^\]]+)\]') {
            $currentSection = $Matches[1]
            $profileSections[$currentSection] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        } elseif ($currentSection -and $line -match '^\s*([A-Za-z0-9_]+)\s*=') {
            [void]$profileSections[$currentSection].Add($Matches[1])
        }
    }

    foreach ($section in $upstreamSections.Keys) {
        if (-not $profileSections.ContainsKey($section)) {
            throw "Profile '$ProfileIni' is missing upstream INI section [$section]."
        }
        foreach ($key in $upstreamSections[$section]) {
            if (-not $profileSections[$section].Contains($key)) {
                throw "Profile '$ProfileIni' is missing [$section] $key. Refresh the profile before building."
            }
        }
    }
}

if ($env:OS -ne "Windows_NT") {
    throw "This build currently supports Windows x64 only."
}
if ([Environment]::Is64BitOperatingSystem -eq $false) {
    throw "A 64-bit Windows installation is required."
}

$repoRoot = $PSScriptRoot
$upstreamRoot = Join-Path $repoRoot "upstream\HOI4-Perf-Accelerator"
$cmakeBuildDir = Join-Path $repoRoot "build\hoi4-engine-accelerator"
$distDir = Join-Path $repoRoot "dist"
$profilePath = Join-Path $repoRoot "profiles\$Profile.ini"

foreach ($tool in @("git", "cmake", "python")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required command '$tool' was not found. Install it and reopen PowerShell."
    }
}
if (-not $SkipSubmoduleUpdate) {
    Write-Host "[1/7] Initializing pinned submodules..."
    Invoke-Checked -Command "git" -Arguments @("-C", $repoRoot, "submodule", "update", "--init", "--recursive")
} else {
    Write-Host "[1/7] Skipping submodule update (CI checkout already fetched recursive submodules)."
}

if (-not (Test-Path -LiteralPath (Join-Path $upstreamRoot "CMakeLists.txt"))) {
    throw "Upstream source is missing. Submodule initialization did not populate '$upstreamRoot'."
}

$requiredSdkFiles = @(
    "sdk\algo_core\CMakeLists.txt",
    "sdk\sig_engine\CMakeLists.txt",
    "sdk\engine_core\CMakeLists.txt",
    "sdk\clausewitz_kit\CMakeLists.txt"
)
foreach ($relative in $requiredSdkFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $upstreamRoot $relative))) {
        throw "Missing nested SDK file '$relative'. Run git submodule update --init --recursive."
    }
}

$upstreamIni = Join-Path $upstreamRoot "config\hoi4_perf_accel.ini"
Assert-ProfileMatchesUpstream -UpstreamIni $upstreamIni -ProfileIni $profilePath

Write-Host "[2/7] Configuring MSVC x64 Release build..."
New-Item -ItemType Directory -Force -Path $cmakeBuildDir | Out-Null
Invoke-Checked -Command "cmake" -Arguments @(
    "-S", $upstreamRoot,
    "-B", $cmakeBuildDir,
    "-A", "x64",
    "-DCMAKE_BUILD_TYPE=Release"
)

Write-Host "[3/7] Building plugin, proxy loader and offline tests..."
Invoke-Checked -Command "cmake" -Arguments @(
    "--build", $cmakeBuildDir,
    "--config", "Release",
    "--parallel"
)

$outputDir = Join-Path $upstreamRoot "src\build"
$pluginDll = Join-Path $outputDir "hoi4_perf_accel.dll"
$proxyDll = Join-Path $outputDir "version.dll"
$testExe = Join-Path $outputDir "test_hoi4_offline.exe"
foreach ($path in @($pluginDll, $proxyDll, $testExe)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Expected build output was not produced: $path"
    }
}

Write-Host "[4/7] Running the upstream offline verification suite..."
& $testExe
if ($LASTEXITCODE -ne 0) {
    throw "Offline verification suite failed with exit code $LASTEXITCODE."
}

Write-Host "[5/7] Running PE import and SIMD alignment audits..."
$pythonCheck = & python -c "import pefile, capstone"
if ($LASTEXITCODE -ne 0) {
    throw "Python packages are missing. Run: python -m pip install pefile capstone"
}
Invoke-Checked -Command "python" -Arguments @(
    (Join-Path $upstreamRoot "tools\audit_pe_imports.py"),
    $pluginDll
)
Invoke-Checked -Command "python" -Arguments @(
    (Join-Path $upstreamRoot "tools\audit_pe_imports.py"),
    $proxyDll,
    "--check-no-tls"
)
Invoke-Checked -Command "python" -Arguments @(
    (Join-Path $upstreamRoot "tools\audit_simd_alignment.py"),
    $pluginDll
)

Write-Host "[6/7] Staging the local-use package..."
if (Test-Path -LiteralPath $distDir) {
    Remove-Item -LiteralPath $distDir -Recurse -Force
}
$packageRoot = Join-Path $distDir "HOI4-Engine-Accelerator"
$packagePlugins = Join-Path $packageRoot "plugins"
$packageProfiles = Join-Path $packageRoot "profiles"
$packageLicenses = Join-Path $packageRoot "LICENSES"
New-Item -ItemType Directory -Force -Path $packagePlugins, $packageProfiles, $packageLicenses | Out-Null

Copy-Item -LiteralPath $proxyDll -Destination (Join-Path $packageRoot "version.dll")
Copy-Item -LiteralPath $pluginDll -Destination (Join-Path $packagePlugins "hoi4_perf_accel.dll")
Copy-Item -LiteralPath $profilePath -Destination (Join-Path $packagePlugins "hoi4_perf_accel.ini")
Copy-Item -LiteralPath (Join-Path $repoRoot "profiles\fast.ini") -Destination $packageProfiles
Copy-Item -LiteralPath (Join-Path $repoRoot "profiles\safe.ini") -Destination $packageProfiles
Copy-Item -LiteralPath (Join-Path $repoRoot "install.ps1") -Destination $packageRoot
Copy-Item -LiteralPath (Join-Path $repoRoot "uninstall.ps1") -Destination $packageRoot
Copy-Item -LiteralPath (Join-Path $repoRoot "README.md") -Destination $packageRoot
Copy-Item -LiteralPath (Join-Path $repoRoot "LICENSE") -Destination $packageRoot
Copy-Item -LiteralPath (Join-Path $repoRoot "NOTICE") -Destination $packageRoot
Copy-Item -LiteralPath (Join-Path $repoRoot "dist-SOURCE-CODE.txt") -Destination $packageRoot

Copy-Item -LiteralPath (Join-Path $upstreamRoot "LICENSE") -Destination (Join-Path $packageLicenses "HOI4-Perf-Accelerator-MIT.txt")
foreach ($sdk in @("algo_core", "sig_engine", "engine_core", "clausewitz_kit")) {
    $sdkLicense = Join-Path $upstreamRoot "sdk\$sdk\LICENSE"
    if (Test-Path -LiteralPath $sdkLicense) {
        Copy-Item -LiteralPath $sdkLicense -Destination (Join-Path $packageLicenses "$sdk-GPL-3.0.txt")
    } else {
        throw "Expected dependency licence is missing: $sdkLicense"
    }
}

$thirdPartyLicenses = @(
    @{ Source = "src\third_party\mimalloc\LICENSE"; Name = "mimalloc-LICENSE.txt" },
    @{ Source = "src\third_party\zlib-ng\LICENSE.md"; Name = "zlib-ng-LICENSE.md" },
    @{ Source = "src\third_party\libdeflate\COPYING"; Name = "libdeflate-COPYING.txt" }
)
foreach ($entry in $thirdPartyLicenses) {
    $source = Join-Path $upstreamRoot $entry.Source
    if (Test-Path -LiteralPath $source) {
        Copy-Item -LiteralPath $source -Destination (Join-Path $packageLicenses $entry.Name)
    } else {
        throw "Expected third-party licence is missing: $source"
    }
}
$upstreamCommit = (& git -C $upstreamRoot rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw "Unable to read the pinned upstream commit." }
$buildInfo = [ordered]@{
    project = "mangoking189/hoi4-engine-accelerator"
    upstream = "nsYW/HOI4-Perf-Accelerator"
    upstreamCommit = $upstreamCommit
    profile = $Profile
    architecture = "windows-x64"
    pluginSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $pluginDll).Hash.ToLowerInvariant()
    proxySha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $proxyDll).Hash.ToLowerInvariant()
    builtAtUtc = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ")
}
$buildInfo | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $packageRoot "build-info.json") -Encoding utf8

Write-Host "[7/7] Creating ZIP and checksum..."
$zipPath = Join-Path $distDir "HOI4-Engine-Accelerator-win64.zip"
Compress-Archive -Path (Join-Path $packageRoot "*") -DestinationPath $zipPath -CompressionLevel Optimal -Force
$zipHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zipPath).Hash.ToLowerInvariant()
"$zipHash  $([IO.Path]::GetFileName($zipPath))" | Set-Content -LiteralPath (Join-Path $distDir "SHA256SUMS.txt") -Encoding ascii

Write-Host ""
Write-Host "BUILD AND CHECKS PASSED"
Write-Host "Package: $zipPath"
Write-Host "SHA-256: $zipHash"
Write-Host "Selected profile: $Profile"
