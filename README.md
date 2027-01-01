# James' Really Useful Scripts

Personal developer workflows for **PowerShell 7.4+**, on Windows, Linux and macOS. One import exposes discoverable commands for developers, coding agents and CI. Optional tools are checked when used, never launched or installed during import.

## Load in a profile

Clone the repository and add this to `$PROFILE` (use your own clone path):

```powershell
Import-Module 'C:\src\useful-scripts\UsefulScripts\UsefulScripts.psd1'
```

Do not copy just the source `UsefulScripts` directory: source loading uses its sibling domain directories. To create a **self-contained module** for `$env:PSModulePath`:

```powershell
Import-Module .\UsefulScripts\UsefulScripts.psd1
Export-UsefulScriptsModule -Destination .\artifacts\module
# Copy artifacts/module/UsefulScripts into a Modules directory on PSModulePath.
# The destination must not already contain a UsefulScripts folder.
```

The manifest declares every public function and alias for command autoloading. Import uses a fixed list of domain files, not recursive discovery. A missing or broken file terminates import rather than leaving a silently incomplete profile. Source files under domains are implementation files, not standalone modules (the existing `git\New-GitWorktree.psm1` remains independently importable).

## Discover and use

```powershell
Get-UsefulScriptInfo
Get-UsefulScriptCommand -Name '*Git*'
Get-Help Invoke-NodeCheck -Full
Test-UsefulScriptDependency | Format-Table

# Install a specific missing tool on Windows only after confirming:
Install-UsefulScriptDependency -Name node -WhatIf
Install-UsefulScriptDependency -Name node

# Read-only discovery before selecting a workflow:
Get-DeveloperEnvironment
Get-GitRepositoryStatus
Get-NodeProject

# Build/test project code; no implicit package restore:
Invoke-DeveloperCheck -Path . -Ecosystem Node -WhatIf
Invoke-DeveloperCheck -Path . -Ecosystem Node -Restore
```

| Domain | Workflows |
| --- | --- |
| [Git](git/README.md) | Bounded repository discovery, batch fetch/fast-forward sync, status, worktrees, safe branch cleanup and soft undo |
| [Azure](azure/README.md) | Explicit subscription scope, provider registration, quotas, deployment validate/what-if and scoped failed-pod cleanup |
| [Build / CI](build/README.md) | Strict SemVer tags, one-command ecosystem checks and standalone module export |
| [Containers](docker/README.md) | Docker context, non-destructive Desktop restart and ARM64/multi-platform Buildx |
| [.NET](dotnet/README.md) | Build/test with architecture selection, EF migrations, local/remote NuGet asset inspection |
| [JSON](json/README.md) | Streaming JSONL read/write and two-pass heterogeneous-schema CSV conversion |
| [Python](python/README.md) | Project-local virtual environments, requirements installation and dependency diagnostics |
| [Node / npm](node/README.md) | Lockfile-aware script discovery and reproducible npm checks |
| [Windows / ARM64](windows/README.md) | OS/process emulation diagnostics and non-executing PE/ELF architecture inspection |

## Safety and automation contract

Commands return objects or data, not `Format-Table` records or success messages mixed into the pipeline. Native failures throw; the next workflow step does not run. Use `-Verbose` for successful tool diagnostics. Formatting and `ConvertTo-Json` belong at the call site.

Mutations support `-WhatIf` and `-Confirm`; destructive or machine-wide operations confirm by default. A preview can perform reads (including authenticated Azure queries), but does not mutate the target. For an **already approved** unattended operation, pass `-Confirm:$false` explicitly. Nothing self-elevates, signs in, installs an Azure extension, or installs a tool as a side effect of another command. Missing dependencies produce installation guidance; selected Windows dependencies can be installed using the separate confirmation-gated WinGet command. Windows `.cmd`/`.bat` shims reject command-interpreter metacharacters in arguments and executable paths before launch, including read-only probes under `-WhatIf`. Use an actual native executable when you need values containing these characters.

These are workflow helpers, **not an execution sandbox**. Builds, tests, Dockerfiles, Git hooks, npm scripts and Python package builds can execute repository code. Only operate on trusted projects. Do not pipe cloud responses or tool errors into public agent logs without reviewing them for sensitive content.

See [agent usage](docs/AGENT-USAGE.md), the [audit and design decisions](docs/OVERHAUL.md), and [v1 migration notes](docs/MIGRATION.md) before upgrading an existing profile.

## Development

```powershell
# Explicit development-only setup, not required to import/use the module:
Install-Module Pester -RequiredVersion 5.7.1 -Scope CurrentUser
Install-Module PSScriptAnalyzer -RequiredVersion 1.24.0 -Scope CurrentUser
.\tools\Test.ps1
```

The validation entry point parses all PowerShell, runs the configured analyzer rules, and executes offline Pester contracts and real temporary Git fixtures. CI targets Windows x64/ARM64, Linux and macOS and exports an installable module. Cloud, registry and package-service mutations are mocked, not performed in tests. Hardware/emulation and authenticated-service behavior still need appropriate integration environments.

## Support and license

These scripts are primarily for personal use; review them before using them on important projects. Contributions are welcome, with focused tests and documentation. Provided without warranty under the [MIT License](LICENSE).
