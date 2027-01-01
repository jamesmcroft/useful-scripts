function Get-BuildVersion {
    <#
    .SYNOPSIS
    Extracts and validates SemVer from a version, v-tag, or refs/tags/v-tag.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromPipeline)][ValidateNotNullOrEmpty()][string]$VersionString)
    process {
        $version = $VersionString -creplace '^(refs/tags/)?v?', ''
        $numeric = '(0|[1-9][0-9]*)'
        $identifier = '(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)'
        $pattern = "\A$numeric\.$numeric\.$numeric(-$identifier(\.$identifier)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?\z"
        if ($version -cnotmatch $pattern) { throw "'$VersionString' is not a SemVer version or version tag." }
        $version
    }
}

function Invoke-UsefulStep {
    param([string]$Name, [string]$FilePath, [string[]]$ArgumentList, [string]$WorkingDirectory)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $previousCI = $env:CI
    try {
        $env:CI = 'true'
        $output = @(Invoke-UsefulNative -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $WorkingDirectory)
    } finally { $env:CI = $previousCI }
    foreach ($line in $output) { Write-Verbose $line }
    [pscustomobject]@{ Step = $Name; Status = 'Passed'; Duration = $timer.Elapsed; Path = $WorkingDirectory }
}

function Invoke-DeveloperCheck {
    <#
    .SYNOPSIS
    Runs one detected ecosystem's validation workflow; ambiguous roots require an explicit choice.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Path = '.',
        [ValidateSet('Auto', 'DotNet', 'Node', 'Python')][string]$Ecosystem = 'Auto',
        [switch]$Restore
    )
    $root = Resolve-UsefulDirectory $Path
    if ($Ecosystem -eq 'Auto') {
        $detected = @(
            if (Get-ChildItem -LiteralPath $root -File | Where-Object Extension -In @('.sln', '.slnx', '.csproj', '.fsproj')) { 'DotNet' }
            if (Test-Path -LiteralPath (Join-Path $root 'package.json')) { 'Node' }
            if ((Test-Path -LiteralPath (Join-Path $root 'pyproject.toml')) -or (Test-Path -LiteralPath (Join-Path $root 'requirements.txt'))) { 'Python' }
        )
        if ($detected.Count -ne 1) { throw 'Expected exactly one ecosystem at this path. Specify -Ecosystem DotNet, Node or Python.' }
        $Ecosystem = $detected[0]
    }
    if ($PSCmdlet.ShouldProcess($root, "Run $Ecosystem project-controlled checks (restore: $Restore)")) {
        switch ($Ecosystem) {
            DotNet { Invoke-DotNetCheck -Path $root -Restore:$Restore -Confirm:$false }
            Node { Invoke-NodeCheck -Path $root -Restore:$Restore -Confirm:$false }
            Python {
                if ($Restore) { Update-PythonEnvironmentPackages -Path $root -Confirm:$false | Out-Null }
                $python = Get-UsefulPython $root
                Invoke-UsefulStep 'pip-check' $python @('-m', 'pip', '--require-virtualenv', 'check') $root
                Invoke-UsefulStep 'unittest' $python @('-m', 'unittest', 'discover') $root
            }
        }
    }
}

function Export-UsefulScriptsModule {
    <#
    .SYNOPSIS
    Creates a standalone, autoloadable UsefulScripts folder without overwriting an existing destination.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Destination)
    $destinationPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
    $target = Join-Path $destinationPath 'UsefulScripts'
    if (Test-Path -LiteralPath $target) { throw "Destination '$target' already exists. Export to a new directory." }
    if ($PSCmdlet.ShouldProcess($target, 'Export standalone module')) {
        $null = New-Item -ItemType Directory -Path $target -ErrorAction Stop
        foreach ($name in @('UsefulScripts.psd1', 'UsefulScripts.psm1', 'Private.ps1')) {
            Copy-Item -LiteralPath (Join-Path $script:UsefulScriptsModuleRoot $name) -Destination $target -ErrorAction Stop
        }
        foreach ($domain in @('git', 'azure', 'build', 'docker', 'dotnet', 'json', 'python', 'node', 'windows')) {
            $folder = Join-Path $target $domain
            $null = New-Item -ItemType Directory -Path $folder -ErrorAction Stop
            Copy-Item -LiteralPath (Join-Path $script:UsefulScriptsRoot "$domain\$domain.ps1") -Destination $folder -ErrorAction Stop
        }
        Copy-Item -LiteralPath (Join-Path $script:UsefulScriptsRoot 'git\New-GitWorktree.psm1') -Destination (Join-Path $target 'git') -ErrorAction Stop
        Copy-Item -LiteralPath (Join-Path $script:UsefulScriptsRoot 'LICENSE') -Destination $target -ErrorAction Stop
        $target
    }
}
