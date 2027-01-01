# Build and CI workflows

```powershell
Get-BuildVersion 'refs/tags/v1.2.3-rc.1+build.42'
# 1.2.3-rc.1+build.42

Invoke-DeveloperCheck -Path . -Ecosystem DotNet -Restore
Invoke-DeveloperCheck -Path . -Ecosystem Node -WhatIf
Invoke-DeveloperCheck -Path . -Ecosystem Python
Export-UsefulScriptsModule -Destination .\artifacts\module
```

`Get-BuildVersion` accepts strict SemVer, optional `v`, or `refs/tags/` with optional `v`. Missing components, arbitrary branch strings, numeric leading zeroes and invalid metadata are rejected. Build metadata retains its SemVer `+` delimiter; no fallback version is invented. Supply your own explicit branch-to-version policy.

`Invoke-DeveloperCheck` consolidates project validation. Auto-detection examines only the given directory, not every descendant. Multiple/no detected ecosystems require explicit `-Ecosystem`. It executes:

| Ecosystem | Steps |
| --- | --- |
| DotNet | Release build, then `dotnet test --no-build --no-restore` |
| Node | Optional `npm ci`, then required `build` and `test` scripts |
| Python | Optional requirements install, `.venv` pip check, `unittest discover` |

Restore is **off by default**. Node restores suppress install lifecycle scripts; use the domain-specific `Invoke-NodeCheck -AllowInstallScripts` if reviewed native dependencies require them. Python tests use standard `unittest`, not a guessed pytest dependency; test discovery can report zero tests, so maintain meaningful project suites. Use domain commands for architecture, configuration, scripts, hash-enforced requirements and other options.

Steps return `Step`, `Status`, `Duration`, `Path`. The first native failure throws with its tool diagnostics; later steps do not run. Earlier steps are not rolled back. Successful tool output goes to `-Verbose`. Checks set `CI=true` for their child processes and restore the caller's environment afterward; scripts must themselves honor CI and avoid interactive/watch modes.

`Export-UsefulScriptsModule` creates `<Destination>/UsefulScripts` with core code, the explicit domain files and license. It rejects existing destinations; it does not modify your profile or install anything. Put the result in a module search path for autoload, or distribute the CI artifact. Export from the source checkout; the source documentation and tests are not part of the runtime package.
