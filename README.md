# HOI4 Engine Accelerator

**Experimental Windows x64 build of the HOI4 performance plugin. No verified public release yet.**

This repository now has a real Windows build-and-install path. The current engine implementation is the upstream C++20 HOI4 Performance Accelerator, pinned to commit \`a81f1939d1aa4c370b7fd9dcca429b9f94a9d059\` (the v1.2.4 line plus its subsequent transfer-retry fix), with its four SDK submodules pinned to the matching revisions. This repository builds that code, runs its offline verification suite, checks the produced PE files, and packages an installable local build.

It is **not yet a new Rust simulation engine**. The project-specific Rust loader, per-build verified-build whitelist, additional reverse-engineered simulation modules, native Linux implementation, and macOS implementation are not implemented. The current build is Windows x64 only and uses the upstream engine plugin.

## What it actually accelerates

The plugin hooks HOI4's native engine and contains optimizations for simulation hot paths, supply/pathfinding, script evaluation, AI, threading, startup I/O, save/compression work and rendering. The upstream project publishes benchmark results on several large mods, including Millennium Dawn. Those results are upstream measurements, not a guaranteed speedup on every save or PC. See the [upstream project](https://github.com/nsYW/HOI4-Perf-Accelerator) and its [v1.2.4 release notes](https://github.com/nsYW/HOI4-Perf-Accelerator/releases/tag/v1.2.4).

This build does not promise a universal 2× or 3× result. Actual gains depend on the HOI4 build, mod, save, settings and CPU. It also does not add another accelerator on top of HOI4-Perf-Accelerator: it packages that engine implementation as the current Windows backend.

## Build on Windows 11

### Requirements

- Windows x64.
- Visual Studio 2022 with **Desktop development with C++** (MSVC x64 and the MASM x64 assembler).
- CMake 3.22 or newer.
- Git with submodule support.
- Python 3.12 and the packages \`pefile\` and \`capstone\`.

### Commands

Clone the repository with its submodules:

\`\`\`powershell
git clone --recurse-submodules https://github.com/mangoking189/hoi4-engine-accelerator.git
cd hoi4-engine-accelerator
python -m pip install pefile capstone
.\build.ps1 -Profile fast
\`\`\`

The script initializes pinned submodules, configures the upstream CMake project with MSVC x64, builds the plugin and proxy, runs the upstream offline tests, audits the resulting PE imports and SIMD alignment, then creates:

\`\`\`
dist\HOI4-Engine-Accelerator-win64.zip
dist\SHA256SUMS.txt
\`\`\`

Use \`-Profile safe\` to package the conservative profile instead. The workflow in [build-windows.yml](.github/workflows/build-windows.yml) performs the same build and checks on GitHub Actions.

## Install into HOI4

Extract the ZIP to a normal folder. In PowerShell, run:

\`\`\`powershell
.\install.ps1 -GameDir "C:\Program Files (x86)\Steam\steamapps\common\Hearts of Iron IV" -Profile fast
\`\`\`

The installer verifies that \`hoi4.exe\` exists. It installs the plugin and chosen INI under the game's \`plugins\` directory. **It never overwrites an existing \`version.dll\`**. If one already exists (for example, another mod loader), it leaves it untouched and tells you. The plugin will load only if that existing proxy supports loading this plugin; the installer cannot guarantee compatibility with an arbitrary third-party proxy.

To remove the installation, run \`.\uninstall.ps1 -GameDir "<your HOI4 folder>"\`. The uninstaller restores any plugin DLL/INI files backed up by the installer and deletes the proxy only if this installer created it and its hash is unchanged.

## Profiles

- **fast**: enables the upstream simulation and scheduler optimizations for disposable single-player tests. Use this for performance testing, not as evidence that accelerated and unaccelerated campaigns are identical.
- **safe**: disables the upstream \`[sim_accel]\` hooks and scheduler tuning, retaining selected I/O, save, compression and memory features. The name describes a conservative switch set; this repository has **not** independently certified save equivalence or multiplayer safety.

Both profiles use \`body_contract_mode = 2\`, so a hook whose normalized function body no longer matches is expected to sleep rather than run against a changed function. This is a compatibility guard, not a substitute for testing.

## Logs

After launching the game, inspect:

- \`<HOI4 folder>\plugins\hoi4_perf_accel.log\`
- \`<HOI4 folder>\plugins\hoi4_perf_accel_summary.txt\`
- \`<HOI4 folder>\plugins\hoi4_perf_accel_days.csv\`

Benchmark logging is enabled in the supplied profiles. To disable it, set \`log_bench = 0\` in the installed INI.

## Current limitations

1. Only the Windows x64 backend is built here. Proton/Linux and macOS packaging are not implemented by this repository.
2. There is no project-owned verified-build table yet. Dynamic signatures and body contracts come from the upstream plugin; this repository does not certify every HOI4 patch or mod.
3. No independent off/on save-equality campaign has been run by this repository. Do not use this build for fair benchmark comparisons, competitive multiplayer, or save-integrity claims until you have validated the exact game build and mod.
4. The upstream SDKs are GPL-3.0. The plugin itself is MIT-licensed. See [NOTICE](NOTICE); the root MIT licence applies only to first-party files and does not replace dependency licences.
5. The generated ZIP is for local evaluation. Do not republish a binary without satisfying the licences and corresponding-source requirements of all linked components.

## Project direction

The next real engine work is to profile an exact HOI4 build, identify an uncovered simulation bottleneck, implement one semantics-preserving optimization at a time, and prove its result with plain-vs-accelerated saves. Large Rust rewrites or parallel execution changes must not be added just to claim a speedup: HOI4's ordering and random-number behaviour must remain correct.
