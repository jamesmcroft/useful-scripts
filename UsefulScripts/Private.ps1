$script:UsefulDependencies = [ordered]@{
    git = @{ Package = 'Git.Git'; Url = 'https://git-scm.com/downloads' }
    az = @{ Package = 'Microsoft.AzureCLI'; Url = 'https://learn.microsoft.com/cli/azure/install-azure-cli' }
    docker = @{ Package = 'Docker.DockerDesktop'; Url = 'https://docs.docker.com/get-docker/' }
    dotnet = @{ Package = 'Microsoft.DotNet.SDK.10'; Url = 'https://dotnet.microsoft.com/download' }
    python = @{ Package = 'Python.Python.3.13'; Url = 'https://www.python.org/downloads/' }
    node = @{ Package = 'OpenJS.NodeJS.LTS'; Url = 'https://nodejs.org/' }
    npm = @{ Package = 'OpenJS.NodeJS.LTS'; Url = 'https://nodejs.org/' }
    kubectl = @{ Package = 'Kubernetes.kubectl'; Url = 'https://kubernetes.io/docs/tasks/tools/' }
    winget = @{ Package = $null; Url = 'https://learn.microsoft.com/windows/package-manager/winget/' }
}

function Resolve-UsefulExecutable {
    param([Parameter(Mandatory)][string]$Name)
    if ([IO.Path]::IsPathRooted($Name) -or $Name.Contains('\') -or $Name.Contains('/')) {
        $file = Get-Item -LiteralPath $Name -ErrorAction Stop
        if ($file.PSIsContainer) { throw "Executable path '$Name' is a directory." }
        return $file.FullName
    }
    $command = Get-Command ([Management.Automation.WildcardPattern]::Escape($Name)) -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) {
        $dependencyName = if ($Name -eq 'python3') { 'python' } else { $Name }
        $hint = if ($script:UsefulDependencies.Contains($dependencyName)) { $script:UsefulDependencies[$dependencyName].Url } else { 'the tool vendor documentation' }
        throw "Required executable '$Name' was not found on PATH. See $hint. Nothing is installed automatically."
    }
    $command.Source
}

function Invoke-UsefulNative {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [string]$WorkingDirectory,
        [int[]]$SuccessExitCode = @(0),
        [hashtable]$Environment = @{}
    )
    # Read-only native probes must still work inside a caller's -WhatIf scope.
    # Mutating native calls are gated by the public command's ShouldProcess.
    $WhatIfPreference = $false
    $executable = Resolve-UsefulExecutable $FilePath
    if ($IsWindows -and [IO.Path]::GetExtension($executable) -in @('.cmd', '.bat')) {
        foreach ($value in @($executable) + $ArgumentList) {
            if ($value -match '[\x00-\x1f&|<>^()%!"]') {
                throw "Unsafe command-interpreter characters cannot be passed to Windows batch target '$FilePath'. Use a native executable or arguments without batch metacharacters."
            }
        }
    }
    $stderrPath = [IO.Path]::GetTempFileName()
    $pushed = $false
    $extensionSetting = $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL
    $previousEnvironment = @{}
    try {
        foreach ($name in $Environment.Keys) {
            $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
            [Environment]::SetEnvironmentVariable($name, $Environment[$name], 'Process')
        }
        if ($FilePath -eq 'az') { $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'no' }
        if ($WorkingDirectory) {
            Push-Location -LiteralPath $WorkingDirectory -ErrorAction Stop
            $pushed = $true
        }
        $PSNativeCommandUseErrorActionPreference = $false
        $output = @(& $executable @ArgumentList 2> $stderrPath)
        $exitCode = $LASTEXITCODE
        $stderr = Get-Content -LiteralPath $stderrPath -Raw
        if ($exitCode -notin $SuccessExitCode) {
            # Do not echo arguments: native tools can accept credentials as arguments.
            throw "'$FilePath' failed with exit code $exitCode. $stderr $($output -join [Environment]::NewLine)"
        }
        if (-not [string]::IsNullOrWhiteSpace($stderr)) { Write-Verbose $stderr.Trim() }
        $output
    }
    finally {
        foreach ($name in $previousEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process')
        }
        if ($FilePath -eq 'az') { $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = $extensionSetting }
        if ($pushed) { Pop-Location }
        Remove-Item -LiteralPath $stderrPath -Force -ErrorAction Stop
    }
}

function Invoke-UsefulJson {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList,
        [string]$WorkingDirectory
    )
    $text = (Invoke-UsefulNative -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $WorkingDirectory) -join "`n"
    if ([string]::IsNullOrWhiteSpace($text)) { throw "'$FilePath' returned no JSON." }
    ConvertFrom-Json -InputObject $text -Depth 100 -ErrorAction Stop
}

function Resolve-UsefulDirectory {
    param([string]$Path = '.')
    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if (-not $item.PSIsContainer -or $item.PSProvider.Name -ne 'FileSystem') {
        throw "'$Path' must be a filesystem directory."
    }
    $item.FullName
}

function Test-UsefulScriptDependency {
    <#
    .SYNOPSIS
    Reports executable availability without installing or launching anything.
    #>
    [CmdletBinding()]
    param([ValidateSet('git', 'az', 'docker', 'dotnet', 'python', 'node', 'npm', 'kubectl', 'winget')][string[]]$Name = @('git', 'az', 'docker', 'dotnet', 'python', 'node', 'npm', 'kubectl'))
    foreach ($tool in $Name) {
        $commandName = if ($tool -eq 'python' -and -not $IsWindows) { 'python3' } else { $tool }
        $command = Get-Command $commandName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        [pscustomobject]@{
            Name = $tool
            Available = $null -ne $command
            Path = if ($command) { $command.Source } else { $null }
            InstallUrl = $script:UsefulDependencies[$tool].Url
            WingetId = $script:UsefulDependencies[$tool].Package
        }
    }
}

function Install-UsefulScriptDependency {
    <#
    .SYNOPSIS
    Installs a selected dependency with WinGet only after explicit confirmation.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([Parameter(Mandatory)][ValidateSet('git', 'az', 'docker', 'dotnet', 'python', 'node', 'npm', 'kubectl')][string]$Name)
    if (-not $IsWindows) { throw 'Automatic dependency installation is Windows-only. Use Test-UsefulScriptDependency for vendor links.' }
    $dependency = Test-UsefulScriptDependency -Name $Name
    if ($dependency.Available) { return $dependency }
    if ($PSCmdlet.ShouldProcess($dependency.WingetId, 'Install dependency with WinGet (installer may require elevation)')) {
        $null = Invoke-UsefulNative winget @('install', '--id', $dependency.WingetId, '--exact', '--source', 'winget', '--disable-interactivity', '--accept-source-agreements', '--accept-package-agreements')
        [pscustomobject]@{ Name = $Name; Package = $dependency.WingetId; Status = 'Installed'; RestartShell = $true }
    }
}
