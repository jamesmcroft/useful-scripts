function Get-ContainerContext {
    <#
    .SYNOPSIS
    Returns Docker context and server details; fails if the daemon is unavailable.
    #>
    [CmdletBinding()]
    param()
    $context = (Invoke-UsefulNative docker @('context', 'show')) -join ''
    $info = Invoke-UsefulJson docker @('info', '--format', '{{json .}}')
    [pscustomobject]@{ Context = $context; Name = $info.Name; OS = $info.OSType; Architecture = $info.Architecture; ServerVersion = $info.ServerVersion }
}

function Reset-Docker {
    <#
    .SYNOPSIS
    Restarts Docker Desktop using its CLI, without deleting data or shutting down unrelated WSL distributions.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param()
    if ($PSCmdlet.ShouldProcess('Docker Desktop', 'Restart Desktop (running containers will be interrupted; data is retained)')) {
        $null = Invoke-UsefulNative docker @('desktop', 'restart')
        Get-ContainerContext
    }
}

function Invoke-ContainerBuild {
    <#
    .SYNOPSIS
    Builds a tagged single- or multi-platform image with Buildx and an explicit output destination.
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Load')]
    param(
        [string]$Path = '.',
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Tag,
        [ValidateSet('linux/amd64', 'linux/arm64', 'linux/arm/v7', 'windows/amd64', 'windows/arm64')][string[]]$Platform = @('linux/arm64'),
        [string]$Dockerfile = 'Dockerfile',
        [Parameter(Mandatory, ParameterSetName = 'Push')][switch]$Push,
        [Parameter(ParameterSetName = 'Load')][switch]$Load
    )
    $root = Resolve-UsefulDirectory $Path
    $file = if ([IO.Path]::IsPathRooted($Dockerfile)) { $Dockerfile } else { Join-Path $root $Dockerfile }
    $file = (Get-Item -LiteralPath $file -ErrorAction Stop).FullName
    if (-not $Push -and $Platform.Count -ne 1) { throw 'Multi-platform builds require -Push. The default local --load accepts one platform.' }
    if ($Tag.StartsWith('-')) { throw 'Tag must be an image reference, not an option.' }
    if ($PSCmdlet.ShouldProcess($Tag, "Build $($Platform -join ',') from $root (push: $Push)")) {
        $output = if ($Push) { '--push' } else { '--load' }
        $null = Invoke-UsefulNative docker @('buildx', 'build', '--file', $file, '--platform', ($Platform -join ','), '--tag', $Tag, $output, '--', $root)
        [pscustomobject]@{ Tag = $Tag; Platforms = $Platform; Output = if ($Push) { 'Registry' } else { 'Local' }; Status = 'Built' }
    }
}
Set-Alias resetdocker Reset-Docker
