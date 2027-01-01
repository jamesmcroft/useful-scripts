function Get-NodeProject {
    <#
    .SYNOPSIS
    Reports package scripts and lockfile/package-manager intent without executing repository code.
    #>
    [CmdletBinding()]
    param([string]$Path = '.')
    $root = Resolve-UsefulDirectory $Path
    $package = Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    $locks = @('package-lock.json', 'npm-shrinkwrap.json', 'pnpm-lock.yaml', 'yarn.lock') |
        Where-Object { Test-Path -LiteralPath (Join-Path $root $_) }
    [pscustomobject]@{
        Path = $root
        Name = $package['name']
        PackageManager = $package['packageManager']
        LockFiles = @($locks)
        Scripts = if ($package.ContainsKey('scripts')) { @($package.scripts.Keys) } else { @() }
    }
}

function Invoke-NodeCheck {
    <#
    .SYNOPSIS
    Runs required npm scripts, optionally restoring from an npm lockfile; other managers are never guessed.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Path = '.',
        [ValidateNotNullOrEmpty()][string[]]$Script = @('build', 'test'),
        [switch]$Restore,
        [switch]$AllowInstallScripts
    )
    $project = Get-NodeProject $Path
    if (($project.PackageManager -and $project.PackageManager -notmatch '^npm@') -or
        @($project.LockFiles | Where-Object { $_ -in @('pnpm-lock.yaml', 'yarn.lock') }).Count) {
        throw 'This workflow supports npm only. Use the declared pnpm/yarn manager directly rather than creating a second lockfile.'
    }
    foreach ($name in $Script) {
        if ($name.StartsWith('-') -or $name -notin $project.Scripts) { throw "Required npm script '$name' is not defined in package.json." }
    }
    if ($Restore -and -not @($project.LockFiles | Where-Object { $_ -in @('package-lock.json', 'npm-shrinkwrap.json') }).Count) {
        throw 'npm ci requires a committed package-lock.json or npm-shrinkwrap.json.'
    }
    if ($AllowInstallScripts -and -not $Restore) { throw '-AllowInstallScripts requires -Restore.' }
    if ($PSCmdlet.ShouldProcess($project.Path, "Execute npm scripts $($Script -join ', ') (restore: $Restore, install lifecycle scripts: $AllowInstallScripts)")) {
        if ($Restore) {
            $arguments = @('ci', '--no-audit', '--no-fund')
            if (-not $AllowInstallScripts) { $arguments += '--ignore-scripts' }
            Invoke-UsefulStep 'npm-ci' npm $arguments $project.Path
        }
        foreach ($name in $Script) { Invoke-UsefulStep "npm-$name" npm @('run', $name) $project.Path }
    }
}
