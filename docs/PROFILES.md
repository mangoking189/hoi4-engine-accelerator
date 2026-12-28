# Profiles

Both files are complete INI profiles based on the pinned upstream HOI4 Performance Accelerator configuration. They are checked against the upstream INI by \`build.ps1\`; if the upstream adds a configuration key and a profile does not include it, the build stops instead of silently shipping a stale profile.

## Fast profile (\`profiles/fast.ini\`)

For disposable single-player runs and performance testing. It enables the upstream simulation optimizations. This profile is not suitable evidence for fair or competitive comparisons until save equivalence has been tested on the exact game build and mod.

The frame governor remains disabled so tools can continue reading the screen. The strict body-contract guard remains enabled.

## Conservative profile (\`profiles/safe.ini\`)

Disables all \`[sim_accel]\` replacements and thread-pool tuning. It retains selected startup I/O, save, compression and memory features. It is conservative by configuration, but this repository has not independently proved save equality, stability or multiplayer safety.

## Use

Run the build script with the selected profile:

\`\`\`powershell
.\build.ps1 -Profile fast
.\build.ps1 -Profile safe
\`\`\`

The selected profile is installed as \`plugins/hoi4_perf_accel.ini\`; both source profiles are also included in the output ZIP. You can switch profiles by rerunning the installer with the other profile.

Smoke/crash tests and fair baseline runs should use the plain game with the proxy and plugin absent. Do not treat either profile as a substitute for a plain baseline.
