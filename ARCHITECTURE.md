# Architecture and implementation status

## Current working implementation

The repository has a functional **Windows x64 build pipeline** around the upstream HOI4 Performance Accelerator. The engine code is C++20 and is built from the pinned submodule at \`upstream/HOI4-Perf-Accelerator\`. The plugin's four C++ SDK dependencies are nested submodules under that repository's \`sdk/\` directory.

This is an integration/build project today, not yet the complete Rust architecture originally described. The files \`build.ps1\`, \`install.ps1\`, \`uninstall.ps1\` and \`.github/workflows/build-windows.yml\` are first-party implementation. The actual engine hooks, signature resolver and optimizer modules are supplied by the pinned upstream source.

## Pinned source revisions

| Component | Location | Commit |
|---|---|---|
| HOI4 Performance Accelerator | \`upstream/HOI4-Perf-Accelerator\` | \`a81f1939d1aa4c370b7fd9dcca429b9f94a9d059\` |
| algo_core | \`upstream/HOI4-Perf-Accelerator/sdk/algo_core\` | \`80ab76c13e2624fac3a17e29288be3481e6281e0\` |
| clausewitz_kit | \`upstream/HOI4-Perf-Accelerator/sdk/clausewitz_kit\` | \`37fb9ef4c448b904d345409de969fb1b1e8489da\` |
| engine_core | \`upstream/HOI4-Perf-Accelerator/sdk/engine_core\` | \`47f268dbfd66e97e9acfb36f92b42f265f279823\` |
| sig_engine | \`upstream/HOI4-Perf-Accelerator/sdk/sig_engine\` | \`891da3dc3933fba583a8b64f360cb3569deffb6a\` |

The repository's top-level SDK gitlinks mirror these pinned SDK revisions for reference. The actual CMake build uses the nested SDKs found by the upstream CMake project, so clone/update with recursive submodules.

## Build graph

1. \`git submodule update --init --recursive\` checks out the pinned HOI4 plugin and SDK sources.
2. \`build.ps1\` invokes CMake with \`upstream/HOI4-Perf-Accelerator\` as the **source root**. It must not be added with the root repository's \`add_subdirectory()\`, because the upstream CMake project uses \`CMAKE_SOURCE_DIR\` to locate its sources, SDKs and outputs.
3. MSVC x64 builds:
   - \`hoi4_perf_accel.dll\` — the engine plugin;
   - \`version.dll\` — the upstream transparent proxy loader;
   - \`test_hoi4_offline.exe\` — the upstream offline verification suite.
4. The build script executes the offline suite and the upstream PE-import and SIMD-alignment audits before it packages anything.
5. The package carries the plugin, selected INI profile, both profile files, install/uninstall scripts and notices.

Build output is written by the upstream project to \`upstream/HOI4-Perf-Accelerator/src/build/\`. The CMake build directory is \`build/hoi4-engine-accelerator/\`.

## Runtime layout and safe installation

The package expects this layout in the HOI4 game directory:

\`\`\`text
Hearts of Iron IV/
  version.dll                    # installed only if no proxy already exists
  plugins/
    hoi4_perf_accel.dll
    hoi4_perf_accel.ini
\`\`\`

If another \`version.dll\` already exists, the installer preserves it. This avoids overwriting an existing loader, but does not guarantee that the existing loader knows how to load the HOI4 plugin. The plugin's own log must be checked after launch.

The uninstaller uses a per-install manifest and SHA-256 check. It removes \`version.dll\` only when the installer created it and the file still matches the installed proxy hash. Existing plugin DLL/INI files are backed up and restored.

## Compatibility and correctness status

The upstream plugin uses dynamic signatures and normalized body-contract checks and documents support for HOI4 Windows x64 1.20.1+ builds. That is upstream compatibility information, not an independent compatibility certification by this repository.

The following originally planned components are **not implemented**:

- project-owned Rust loader, module registry and optimization modules;
- project-owned per-game-build signature/fingerprint database;
- verified-build allowlist and automatic plain-game fallback;
- project-owned profiling instrumentation;
- independently completed C0/C1/C2/C3/C4 campaign verification;
- native Linux and macOS backends;
- integration with HOI4 Live Tools, the agentic kit or Setup.

Until those exist, this project must be treated as an experimental wrapper around the upstream Windows plugin. Do not claim that every accelerated save is bit-identical or that multiplayer synchronization has been certified.

## Why the engine cannot simply be parallelized

HOI4 simulation includes order-sensitive state updates and random-number consumption. Changing task order, heap tie-breaking, trigger short-circuit order, cache invalidation or event batching can change the campaign even when the game does not crash. New project-owned optimizations must be measured and tested individually against an unaccelerated baseline.

## Licensing boundary

First-party build/install scripts and project documentation are MIT-licensed. The HOI4 Performance Accelerator source is MIT-licensed, while the four statically linked SDKs are GPL-3.0. The upstream tree also contains third-party libraries with their own notices. See [NOTICE](NOTICE) and preserve all upstream licence files when distributing builds.
