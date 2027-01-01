# .NET workflows

```powershell
Invoke-DotNetCheck -Path . -Restore -LockedMode -Architecture arm64
Add-DbMigration -MigrationName InitialCreate -ContextName AppContext `
    -OutputDir Data\Migrations -Project .\src\App -StartupProject .\src\Host -WhatIf
Inspect-NuGetPackage -PackageName System.Text.Json -Filter 'arm64|x64'
Inspect-NuGetPackage -Path .\package.nupkg
Inspect-NuGetPackage -Path .\package.nupkg -ExtractTo .\package-contents -WhatIf
```

Requires .NET SDK for build, migration and remote package inspection. EF migrations
require an explicitly installed compatible `dotnet-ef` tool; restore the project's
local tool manifest or install it yourself with approval. Nothing installs tools
or silently changes project files during import.

Checks build Release then run tests without rebuilding/restoring, with the same
architecture/configuration for both. `-Restore` allows the build to restore assets;
`-LockedMode` adds `RestoreLockedMode=true` and requires `-Restore`.
Use `-Project` when a directory contains multiple solutions/projects.
Tests targeted at ARM64 must run on compatible hardware/emulation; a successful
cross-build alone does not establish runtime compatibility.

EF arguments are assembled once rather than four duplicated branches. It runs in
`-Path` and preserves the caller location. Migrations execute project code, so
review the project before permitting them.

## NuGet asset inspection

Local `-Path` inspection needs no SDK/network and does not execute assemblies.
Remote mode creates an isolated minimal net10.0 project, restores once and removes
temporary files in `finally`. XML attributes are escaped, native failures throw,
and configured feeds are **not** supplemented with a public fallback. The SDK
must support net10.0 (the current LTS). NuGet sources must use HTTPS; pass explicit `-Source` for a
private feed (authentication must already be configured). No secret arguments
are constructed by the helper. Floating `-Version '*'` selects the latest stable
version according to NuGet, not lexical folder sorting; pin a version for CI.

Output is one object per archive entry: `Path`, `Size`, `RuntimeIdentifier`,
`Architecture`. The architecture is a **path hint**, not binary compatibility proof.
No extraction occurs unless `-ExtractTo` is supplied. Existing destinations and
traversal entries are rejected; archives are not executed. Treat package contents
as untrusted and constrain disk/network resources externally for untrusted input.
