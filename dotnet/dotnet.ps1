function Add-DbMigration {
    <#
    .SYNOPSIS
    Adds an EF migration with optional context, output, project and startup project.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z_][a-zA-Z0-9_]*$')][string]$MigrationName,
        [string]$ContextName,
        [string]$OutputDir,
        [string]$Path = '.',
        [string]$Project,
        [string]$StartupProject
    )
    $root = Resolve-UsefulDirectory $Path
    $arguments = @('ef', 'migrations', 'add', $MigrationName)
    if ($ContextName) { $arguments += @('--context', $ContextName) }
    if ($OutputDir) { $arguments += @('--output-dir', $OutputDir) }
    if ($Project) { $arguments += @('--project', $Project) }
    if ($StartupProject) { $arguments += @('--startup-project', $StartupProject) }
    if ($PSCmdlet.ShouldProcess($root, "Generate EF migration $MigrationName")) {
        Invoke-UsefulStep 'ef-migration' 'dotnet' $arguments $root
    }
}

function Invoke-DotNetCheck {
    <#
    .SYNOPSIS
    Runs restore (opt-in), build and test in sequence, stopping on native failures.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$Path = '.',
        [string]$Project,
        [ValidateSet('Debug', 'Release')][string]$Configuration = 'Release',
        [ValidateSet('x64', 'x86', 'arm64')][string]$Architecture,
        [switch]$Restore,
        [switch]$LockedMode
    )
    $root = Resolve-UsefulDirectory $Path
    $target = if ($Project) { @($Project) } else { @() }
    $archArgs = if ($Architecture) { @('--arch', $Architecture) } else { @() }
    if ($LockedMode -and -not $Restore) { throw '-LockedMode requires -Restore.' }
    if ($PSCmdlet.ShouldProcess($root, "Run .NET build and test (restore: $Restore, arch: $Architecture)")) {
        if ($Restore) {
            # Restore through build so configuration and architecture select matching assets.
            $restoreArgs = if ($LockedMode) { @('-p:RestoreLockedMode=true') } else { @() }
            Invoke-UsefulStep 'restore-build' dotnet (@('build') + $target + @('--configuration', $Configuration, '--nologo') + $archArgs + $restoreArgs) $root
        } else {
            Invoke-UsefulStep 'build' dotnet (@('build') + $target + @('--configuration', $Configuration, '--no-restore', '--nologo') + $archArgs) $root
        }
        Invoke-UsefulStep 'test' dotnet (@('test') + $target + @('--configuration', $Configuration, '--no-build', '--no-restore', '--nologo') + $archArgs) $root
    }
}

function Inspect-NuGetPackage {
    <#
    .SYNOPSIS
    Inspects ZIP entries from a local nupkg or an isolated package restore, returning architecture and RID objects.
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Remote')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Remote')][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._-]*$')][string]$PackageName,
        [Parameter(ParameterSetName = 'Remote')][ValidateNotNullOrEmpty()][string]$Version = '*',
        [Parameter(ParameterSetName = 'Remote')][ValidateNotNullOrEmpty()][string[]]$Source = @('https://api.nuget.org/v3/index.json'),
        [Parameter(ParameterSetName = 'Remote')][ValidateNotNullOrEmpty()][string]$NuGetConfig,
        [Parameter(Mandatory, ParameterSetName = 'Local')][string]$Path,
        [string]$ExtractTo,
        [string]$Filter
    )
    if ($Version -match '[$@%]') { throw 'NuGet versions cannot contain MSBuild expansion characters ($, @ or %).' }
    $packageVersion = if ($Version.Contains('*') -or $Version[0] -in @('[', '(')) { $Version } else { "[$Version]" }
    if ($NuGetConfig) { $configPath = (Get-Item -LiteralPath $NuGetConfig -ErrorAction Stop).FullName }
    $target = if ($Path) { $Path } else { "$PackageName $Version" }
    if ($Filter) { $null = [regex]::new($Filter) }
    if ($ExtractTo) {
        $extractPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ExtractTo)
        if (Test-Path -LiteralPath $extractPath) { throw "Extraction destination '$extractPath' already exists." }
    }
    if (-not $PSCmdlet.ShouldProcess($target, 'Inspect package (remote mode restores to temporary storage; extraction is opt-in)')) { return }
    $workDir = $null
    try {
        if ($Path) {
            $packagePath = (Get-Item -LiteralPath $Path -ErrorAction Stop).FullName
        } else {
            $workDir = Join-Path ([IO.Path]::GetTempPath()) "useful-nuget-$([guid]::NewGuid().ToString('N'))"
            $null = New-Item -ItemType Directory -Path $workDir
            $xml = [xml]'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><NuGetAudit>false</NuGetAudit></PropertyGroup><ItemGroup><PackageReference /></ItemGroup></Project>'
            $reference = $xml.SelectSingleNode('/Project/ItemGroup/PackageReference')
            $reference.SetAttribute('Include', $PackageName)
            $reference.SetAttribute('Version', $packageVersion)
            $projectPath = Join-Path $workDir 'inspect.csproj'
            $xml.Save($projectPath)
            if (-not $NuGetConfig) {
                $configPath = Join-Path $workDir 'NuGet.Config'
                Set-Content -LiteralPath $configPath -Value '<configuration><packageSources><clear /></packageSources></configuration>'
            }
            $packageRoot = Join-Path $workDir 'packages'
            $arguments = @('restore', $projectPath, '--packages', $packageRoot, '--configfile', $configPath, '--nologo')
            foreach ($feed in $Source) {
                if ($feed -notmatch '^https://') { throw 'Remote package sources must use HTTPS. Use -Path for local packages.' }
                $arguments += @('--source', $feed)
            }
            $null = Invoke-UsefulNative dotnet $arguments -WorkingDirectory $workDir
            $packages = @(Get-ChildItem -LiteralPath (Join-Path $packageRoot $PackageName.ToLowerInvariant()) -Recurse -Filter '*.nupkg' -File)
            if ($packages.Count -ne 1) { throw "Expected one resolved nupkg for '$PackageName', found $($packages.Count)." }
            $packagePath = $packages[0].FullName
        }
        $zip = [IO.Compression.ZipFile]::OpenRead($packagePath)
        try {
            if ($ExtractTo) {
                # Validate every entry before extraction, including entries excluded by -Filter.
                $prefix = $extractPath.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
                foreach ($entry in $zip.Entries) {
                    $relative = $entry.FullName.Replace('\', [IO.Path]::DirectorySeparatorChar).Replace('/', [IO.Path]::DirectorySeparatorChar)
                    $resolved = [IO.Path]::GetFullPath([IO.Path]::Combine($extractPath, $relative))
                    if (-not $resolved.StartsWith($prefix, [StringComparison]::Ordinal)) { throw "Unsafe archive entry '$($entry.FullName)'." }
                }
                [IO.Compression.ZipFile]::ExtractToDirectory($packagePath, $extractPath)
            }
            foreach ($entry in $zip.Entries) {
                if ($Filter -and $entry.FullName -notmatch $Filter) { continue }
                $rid = if ($entry.FullName -match '(?:^|/)runtimes/([^/]+)/') { $Matches[1] } else { $null }
                $architecture = switch -Regex ($entry.FullName) {
                    '(?i)(?:^|[/_.-])(arm64|aarch64)(?:[/_.-]|$)' { 'arm64'; break }
                    '(?i)(?:^|[/_.-])(x64|amd64)(?:[/_.-]|$)' { 'x64'; break }
                    '(?i)(?:^|[/_.-])(x86|i[3-6]86)(?:[/_.-]|$)' { 'x86'; break }
                    '(?i)(?:^|[/_.-])arm(?:[/_.-]|$)' { 'arm'; break }
                    default { $null }
                }
                [pscustomobject]@{ Path = $entry.FullName; Size = $entry.Length; RuntimeIdentifier = $rid; Architecture = $architecture }
            }
        } finally { $zip.Dispose() }
    }
    finally {
        if ($workDir) { Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction Stop }
    }
}
