#requires -Version 7.4
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$pester = Get-Module -ListAvailable Pester | Where-Object Version -GE 5.7.1 | Sort-Object Version -Descending | Select-Object -First 1
$analyzer = Get-Module -ListAvailable PSScriptAnalyzer | Where-Object Version -GE 1.24.0 | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester -or -not $analyzer) {
    throw 'Install test dependencies explicitly: Install-Module Pester -RequiredVersion 5.7.1 -Scope CurrentUser; Install-Module PSScriptAnalyzer -RequiredVersion 1.24.0 -Scope CurrentUser'
}
Import-Module $pester.Path
Import-Module $analyzer.Path
$files = Get-ChildItem -LiteralPath $root -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1' |
    Where-Object { $_.FullName -notmatch '[\\/](\.git|artifacts)[\\/]' }
foreach ($file in $files) {
    $parseErrors = $null
    $tokens = $null
    $null = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors) { throw ($parseErrors -join [Environment]::NewLine) }
}
$findings = @(Invoke-ScriptAnalyzer -Path $root -Recurse -Settings (Join-Path $root 'PSScriptAnalyzerSettings.psd1'))
if ($findings.Count) {
    $findings | Format-Table -AutoSize | Out-Host
    throw "PSScriptAnalyzer reported $($findings.Count) findings."
}
$configuration = New-PesterConfiguration
$configuration.Run.Path = @((Join-Path $root 'tests'), (Join-Path $root 'git\tests'))
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Detailed'
$configuration.TestResult.Enabled = $true
$configuration.TestResult.OutputPath = Join-Path $root 'artifacts\test-results.xml'
$result = Invoke-Pester -Configuration $configuration
if ($result.FailedCount -or $result.FailedContainersCount) { throw 'Tests failed.' }
