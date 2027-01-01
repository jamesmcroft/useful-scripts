# Agent and unattended usage

Import the manifest once per PowerShell process; do not rely on activation or state
from a previous shell.

```powershell
$ErrorActionPreference = 'Stop'
Import-Module .\UsefulScripts\UsefulScripts.psd1 -DisableNameChecking
Get-UsefulScriptCommand | ConvertTo-Json -Depth 5
Test-UsefulScriptDependency -Name git,dotnet | ConvertTo-Json
Get-GitRepositoryStatus -Path . | ConvertTo-Json
```

Use **canonical function names**, named parameters, explicit paths, subscription
IDs, context and architecture. Aliases are for people, not a required agent API.
`Get-UsefulScriptCommand` returns `Name`, help `Synopsis`, `SupportsWhatIf` and
parameter names. `Get-Command <name> -Syntax` and `Get-Help` provide parameter sets.

1. Discover tool availability and project state using read-only commands.
2. Select a bounded workflow; inspect project scripts before executing repository code.
3. Preview target mutations with `-WhatIf`; reviews may still query remote state.
4. Obtain approval for the specific mutation/installation. Never install a missing
   dependency or suppress a confirmation merely because an agent is running.
5. Execute with approved parameters; pass `-Confirm:$false` only when authorized.
6. Treat any terminating error as failure. Inspect actual state before retrying:
   multi-step commands are not transactions, and preceding steps may have succeeded.

For example, after restore/build/test has been approved:

```powershell
try {
    Invoke-DotNetCheck -Path C:\src\app -Architecture arm64 -Restore -LockedMode `
        -Confirm:$false | ConvertTo-Json -Depth 5
}
catch {
    Write-Error $_
    exit 1
}
```

Native exit failures are converted to terminating PowerShell errors. A containing
CLI script should catch them and exit nonzero; do not rely on a prior
`$LASTEXITCODE` after catching an error. Successful step records have `Status=Passed`;
an earlier emitted record does not imply the entire pipeline succeeded. Capture
the result before serializing when you need all-or-nothing publication.

No background/watch sessions or hidden installs are started. Checks set `CI=true`
for child steps but cannot guarantee third-party scripts honor it; apply job
timeouts externally (the repository's own CI does). Logs/errors may contain
project or cloud data: redact before publishing. Do not put secrets in command
arguments, profile snippets, recorded JSONL or build tags.
