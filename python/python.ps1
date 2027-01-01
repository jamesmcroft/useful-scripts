function Get-UsefulPython {
    param([string]$Path)
    $relative = if ($IsWindows) { '.venv\Scripts\python.exe' } else { '.venv/bin/python' }
    $interpreter = Join-Path $Path $relative
    if (-not (Test-Path -LiteralPath $interpreter -PathType Leaf)) {
        throw "Project virtual environment not found at '$interpreter'. Run New-PythonEnvironment first."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.venv\pyvenv.cfg') -PathType Leaf)) {
        throw "Project virtual environment at '$Path' is missing pyvenv.cfg. Repair or recreate it before using it."
    }
    $interpreter
}

function New-PythonEnvironment {
    <#
    .SYNOPSIS
    Creates or reuses .venv without modifying the caller's activation; requirement installation is opt-in.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Path = '.',
        [ValidateNotNullOrEmpty()][string]$Python = $(if ($IsWindows) { 'python' } else { 'python3' }),
        [switch]$InstallRequirements,
        [switch]$RequireHashes
    )
    $root = Resolve-UsefulDirectory $Path
    if ($RequireHashes -and -not $InstallRequirements) { throw '-RequireHashes requires -InstallRequirements.' }
    $venv = Join-Path $root '.venv'
    if ($PSCmdlet.ShouldProcess($venv, "Create/reuse virtual environment (install requirements: $InstallRequirements)")) {
        if (-not (Test-Path -LiteralPath $venv)) {
            $null = Invoke-UsefulNative $Python @('-m', 'venv', $venv) -WorkingDirectory $root
        }
        $interpreter = Get-UsefulPython $root
        if ($InstallRequirements) {
            Update-PythonEnvironmentPackages -Path $root -RequireHashes:$RequireHashes -Confirm:$false | Out-Null
        }
        [pscustomobject]@{ Path = $venv; Python = $interpreter; Status = 'Ready'; Activated = $false }
    }
}

function Restart-PythonEnvironment {
    <#
    .SYNOPSIS
    Returns the existing project interpreter without fragile activation or caller-session changes.
    #>
    [CmdletBinding()]
    param([string]$Path = '.')
    $root = Resolve-UsefulDirectory $Path
    [pscustomobject]@{ Path = Join-Path $root '.venv'; Python = Get-UsefulPython $root; Status = 'Ready'; Activated = $false }
}

function Find-PythonDependencyIssues {
    <#
    .SYNOPSIS
    Checks .venv dependencies and returns outdated package objects, stopping on dependency conflicts.
    #>
    [CmdletBinding()]
    param([string]$Path = '.')
    $root = Resolve-UsefulDirectory $Path
    $interpreter = Get-UsefulPython $root
    $null = Invoke-UsefulNative $interpreter @('-m', 'pip', '--require-virtualenv', 'check') -WorkingDirectory $root
    Invoke-UsefulJson $interpreter @('-m', 'pip', '--require-virtualenv', 'list', '--outdated', '--format=json', '--disable-pip-version-check') -WorkingDirectory $root
}

function Update-PythonEnvironmentPackages {
    <#
    .SYNOPSIS
    Installs project requirements into .venv; refuses unsafe inference of transitive extras.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Path = '.',
        [string]$Requirements = 'requirements.txt',
        [switch]$RequireHashes,
        [switch]$RemoveExtras
    )
    if ($RemoveExtras) { throw '-RemoveExtras was removed: requirements files do not describe the complete transitive dependency graph. Use a reviewed lockfile with uv sync --locked or pip-tools pip-sync.' }
    $root = Resolve-UsefulDirectory $Path
    $interpreter = Get-UsefulPython $root
    $file = if ([IO.Path]::IsPathRooted($Requirements)) { $Requirements } else { Join-Path $root $Requirements }
    $file = (Get-Item -LiteralPath $file -ErrorAction Stop).FullName
    if ($PSCmdlet.ShouldProcess($interpreter, "Install requirements from $file (package build code may execute)")) {
        $arguments = @('-m', 'pip', '--require-virtualenv', 'install', '--no-input', '--disable-pip-version-check', '--requirement', $file)
        if ($RequireHashes) { $arguments += '--require-hashes' }
        $null = Invoke-UsefulNative $interpreter $arguments -WorkingDirectory $root
        $null = Invoke-UsefulNative $interpreter @('-m', 'pip', '--require-virtualenv', 'check') -WorkingDirectory $root
        [pscustomobject]@{ Python = $interpreter; Requirements = $file; Status = 'Installed' }
    }
}

Set-Alias pyenv New-PythonEnvironment
Set-Alias pyrestart Restart-PythonEnvironment
Set-Alias pydeps Find-PythonDependencyIssues
Set-Alias pyreconcile Update-PythonEnvironmentPackages
