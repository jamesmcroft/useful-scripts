BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'UsefulScripts\UsefulScripts.psd1') -Force -DisableNameChecking
}

Describe 'Module contract' {
    It 'exports exactly its manifest contract and no implementation helpers' {
        $manifest = Import-PowerShellDataFile (Join-Path $repoRoot 'UsefulScripts\UsefulScripts.psd1')
        $module = Get-Module UsefulScripts
        @(Compare-Object @($manifest.FunctionsToExport | Sort-Object) @($module.ExportedFunctions.Keys | Sort-Object)).Count | Should -Be 0
        @(Compare-Object @($manifest.AliasesToExport | Sort-Object) @($module.ExportedAliases.Keys | Sort-Object)).Count | Should -Be 0
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Invoke-UsefulNative'
        @(Get-UsefulScriptCommand).Count | Should -Be $manifest.FunctionsToExport.Count
    }

    It 'imports without invoking external tools' {
        $probe = Join-Path $TestDrive 'no-tools.ps1'
        Set-Content -LiteralPath $probe -Value @'
param($Manifest)
$ErrorActionPreference = 'Stop'
$env:PATH = ''
Import-Module $Manifest -DisableNameChecking
if ((Test-UsefulScriptDependency -Name git).Available) { throw 'Expected no Git on PATH.' }
Get-BuildVersion v1.2.3
'@
        $result = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $probe (Join-Path $repoRoot 'UsefulScripts\UsefulScripts.psd1')
        $LASTEXITCODE | Should -Be 0
        $result | Should -Be '1.2.3'
    }

    It 'keeps dependencies optional and produces actionable missing-tool errors' {
        InModuleScope UsefulScripts {
            { Resolve-UsefulExecutable 'useful-scripts-tool-that-does-not-exist' } | Should -Throw '*not found on PATH*'
        }
    }

    It 'packages a self-contained module with working aliases and matching exports' {
        $package = Export-UsefulScriptsModule -Destination (Join-Path $TestDrive 'package')
        $manifestPath = Join-Path $package 'UsefulScripts.psd1'
        $probe = Join-Path $TestDrive 'package-probe.ps1'
        Set-Content -LiteralPath $probe -Value @'
param($Manifest)
$ErrorActionPreference = 'Stop'
Import-Module $Manifest -DisableNameChecking
if ((Get-Alias gitworktree).Definition -ne 'New-GitWorktree') { throw 'Missing alias.' }
Get-BuildVersion v2.3.4
'@
        $result = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $probe $manifestPath
        $LASTEXITCODE | Should -Be 0
        $result | Should -Be '2.3.4'
        { Export-UsefulScriptsModule -Destination (Split-Path $package -Parent) } | Should -Throw '*already exists*'
    }

    It 'does not create a package during WhatIf' {
        Export-UsefulScriptsModule -Destination (Join-Path $TestDrive 'preview') -WhatIf
        Test-Path -LiteralPath (Join-Path $TestDrive 'preview') | Should -BeFalse
    }
}

Describe 'Native process boundary' {
    It 'resolves explicit executable paths literally in bracketed directories' {
        InModuleScope UsefulScripts {
            $folder = Join-Path $TestDrive 'app [old]'
            $null = New-Item -ItemType Directory -Path $folder
            $file = Join-Path $folder 'python.exe'
            $null = New-Item -ItemType File -Path $file
            Resolve-UsefulExecutable $file | Should -BeExactly $file
            Push-Location -LiteralPath $TestDrive
            try { Resolve-UsefulExecutable '.\app [old]\python.exe' | Should -BeExactly $file }
            finally { Pop-Location }
            { Resolve-UsefulExecutable $folder } | Should -Throw '*is a directory*'
        }
    }

    It 'preserves argument boundaries and caller location' {
        InModuleScope UsefulScripts {
            $before = (Get-Location).Path
            $script = Join-Path $TestDrive 'echo args.ps1'
            Set-Content -LiteralPath $script -Value 'param([string]$Value); $Value | ConvertTo-Json -Compress'
            $value = 'a space; $(not-code) "quote" [bracket]'
            $text = Invoke-UsefulNative (Get-Process -Id $PID).Path @('-NoProfile', '-File', $script, '-Value', $value) -WorkingDirectory $TestDrive
            ($text | ConvertFrom-Json) | Should -Be $value
            (Get-Location).Path | Should -Be $before
        }
    }

    It 'throws on nonzero exit and restores caller location' {
        InModuleScope UsefulScripts {
            $before = (Get-Location).Path
            { Invoke-UsefulNative (Get-Process -Id $PID).Path @('-NoProfile', '-Command', '[Console]::Error.WriteLine("fixture failure"); exit 7') -WorkingDirectory $TestDrive } | Should -Throw '*exit code 7*fixture failure*'
            (Get-Location).Path | Should -Be $before
        }
    }

    It 'keeps successful stderr out of JSON and rejects empty or malformed JSON' {
        InModuleScope UsefulScripts {
            $native = (Get-Process -Id $PID).Path
            (Invoke-UsefulJson $native @('-NoProfile', '-Command', '[Console]::Error.WriteLine("diagnostic"); ''{"ok":true}''')).ok | Should -BeTrue
            { Invoke-UsefulJson $native @('-NoProfile', '-Command', 'exit 0') } | Should -Throw '*no JSON*'
            { Invoke-UsefulJson $native @('-NoProfile', '-Command', '''not json''') } | Should -Throw
        }
    }

    It 'rejects Windows batch metacharacters before a batch target is launched' -Skip:(-not $IsWindows) {
        InModuleScope UsefulScripts {
            $batch = Join-Path $TestDrive 'native fixture.cmd'
            $marker = Join-Path $TestDrive 'batch-called.txt'
            Set-Content -LiteralPath $batch -Value @('@echo off', 'echo called>"%~dp0batch-called.txt"', 'echo safe')
            foreach ($value in @('&', '|', '<', '>', '^', '(', ')', '%PATH%', '!', '"', "line`nnext", "line`rnext")) {
                { Invoke-UsefulNative $batch @($value) } | Should -Throw '*command-interpreter characters*'
                Test-Path -LiteralPath $marker | Should -BeFalse
            }
            Invoke-UsefulNative $batch @('ordinary argument') | Should -Be 'safe'
            Test-Path -LiteralPath $marker | Should -BeTrue
            $unsafePath = Join-Path $TestDrive 'unsafe&fixture.cmd'
            Copy-Item -LiteralPath $batch -Destination $unsafePath
            { Invoke-UsefulNative $unsafePath } | Should -Throw '*command-interpreter characters*'
        }
    }

    It 'restores per-process environment overrides after success and failure' {
        InModuleScope UsefulScripts {
            $native = (Get-Process -Id $PID).Path
            $previous = $env:USEFUL_NATIVE_FIXTURE
            try {
                $env:USEFUL_NATIVE_FIXTURE = 'before'
                Invoke-UsefulNative $native @('-NoProfile', '-Command', '$env:USEFUL_NATIVE_FIXTURE') -Environment @{ USEFUL_NATIVE_FIXTURE = 'child' } | Should -Be 'child'
                $env:USEFUL_NATIVE_FIXTURE | Should -Be 'before'
                { Invoke-UsefulNative $native @('-NoProfile', '-Command', 'exit 3') -Environment @{ USEFUL_NATIVE_FIXTURE = 'failure' } } | Should -Throw '*exit code 3*'
                $env:USEFUL_NATIVE_FIXTURE | Should -Be 'before'
            } finally { $env:USEFUL_NATIVE_FIXTURE = $previous }
        }
    }
}
