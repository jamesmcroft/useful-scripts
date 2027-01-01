#requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:UsefulScriptsModuleRoot = $PSScriptRoot
$script:UsefulScriptsRoot = if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'git')) {
    $PSScriptRoot
} else {
    Split-Path -Parent $PSScriptRoot
}

. (Join-Path $PSScriptRoot 'Private.ps1')
foreach ($domain in @('git', 'azure', 'build', 'docker', 'dotnet', 'json', 'python', 'node', 'windows')) {
    . (Join-Path $script:UsefulScriptsRoot "$domain\$domain.ps1")
}
Import-Module (Join-Path $script:UsefulScriptsRoot 'git\New-GitWorktree.psm1') -Scope Local -Force

function Get-UsefulScriptInfo {
    <#
    .SYNOPSIS
    Returns the loaded version, source paths and exported command names.
    #>
    [CmdletBinding()]
    param()
    $manifest = Import-PowerShellDataFile (Join-Path $script:UsefulScriptsModuleRoot 'UsefulScripts.psd1')
    [pscustomobject]@{
        Version = $manifest.ModuleVersion
        RepoRoot = $script:UsefulScriptsRoot
        ModuleRoot = $script:UsefulScriptsModuleRoot
        FunctionCount = $manifest.FunctionsToExport.Count
        AliasCount = $manifest.AliasesToExport.Count
        Functions = $manifest.FunctionsToExport
        Aliases = $manifest.AliasesToExport
    }
}

function Get-UsefulScriptCommand {
    <#
    .SYNOPSIS
    Discovers commands, parameters and preview support without executing workflows.
    #>
    [CmdletBinding()]
    param([string]$Name = '*')
    $manifest = Import-PowerShellDataFile (Join-Path $script:UsefulScriptsModuleRoot 'UsefulScripts.psd1')
    foreach ($commandName in $manifest.FunctionsToExport | Where-Object { $_ -like $Name }) {
        $command = Get-Command $commandName -CommandType Function -ErrorAction Stop
        [pscustomobject]@{
            Name = $commandName
            Synopsis = (Get-Help $commandName).Synopsis
            SupportsWhatIf = $command.Parameters.ContainsKey('WhatIf')
            Parameters = @($command.Parameters.Keys | Where-Object {
                $_ -notin [System.Management.Automation.PSCmdlet]::CommonParameters -and
                $_ -notin [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
            })
        }
    }
}

$manifest = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'UsefulScripts.psd1')
Export-ModuleMember -Function $manifest.FunctionsToExport -Alias $manifest.AliasesToExport
