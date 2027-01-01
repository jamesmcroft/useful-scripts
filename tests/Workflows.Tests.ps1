Import-Module (Join-Path $PSScriptRoot '..\UsefulScripts\UsefulScripts.psd1') -Force -DisableNameChecking

InModuleScope UsefulScripts {
    Describe 'Explicit native workflows' {
        BeforeEach {
            Mock Invoke-UsefulNative { @() }
            Mock Invoke-UsefulJson { throw 'Unexpected JSON command' }
        }

        It 'does not run container or Kubernetes mutations during WhatIf' {
            Reset-Docker -WhatIf
            Remove-FailedKubernetesPods -Context fixture -WhatIf
            Should -Invoke Invoke-UsefulNative -Times 0
        }

        It 'requires explicit multi-platform publishing' {
            $null = New-Item -ItemType File -Path (Join-Path $TestDrive 'Dockerfile') -Force
            { Invoke-ContainerBuild -Path $TestDrive -Tag example:test -Platform linux/arm64,linux/amd64 } | Should -Throw '*require -Push*'
            Invoke-ContainerBuild -Path $TestDrive -Tag example:test -Platform linux/arm64,linux/amd64 -Push -Confirm:$false
            Should -Invoke Invoke-UsefulNative -Times 1 -ParameterFilter {
                $FilePath -eq 'docker' -and '--push' -in $ArgumentList -and 'linux/arm64,linux/amd64' -in $ArgumentList
            }
        }

        It 'keeps subscription selection out of quota reads and shares the scope map' {
            Mock Invoke-UsefulJson { [pscustomobject]@{ name = 'quota' } } -ParameterFilter { $ArgumentList[0] -eq 'extension' }
            Mock Invoke-UsefulJson {
                [pscustomobject]@{ name = 'family'; properties = @{ name = @{ localizedValue = 'Family' }; limit = @{ value = 10 } } }
            } -ParameterFilter { $ArgumentList[0] -eq 'quota' }
            $result = Get-AzureQuota -SubscriptionId fixture -Locations eastus -Type Compute
            $result.Scope | Should -Be '/subscriptions/fixture/providers/Microsoft.Compute/locations/eastus'
            $result.Limit | Should -Be 10
            Should -Invoke Invoke-UsefulJson -Times 1 -ParameterFilter {
                $ArgumentList[0] -eq 'quota' -and '--subscription' -in $ArgumentList -and 'fixture' -in $ArgumentList
            }
            Should -Invoke Invoke-UsefulNative -Times 0
        }

        It 'never silently installs Azure extensions' {
            Mock Invoke-UsefulJson { @() }
            { Get-AzureQuota -SubscriptionId fixture -Locations eastus -Type Compute } | Should -Throw '*extension is required*'
            Should -Invoke Invoke-UsefulNative -Times 0
        }

        It 'does not submit quota decreases or requests during previews' {
            Mock Invoke-UsefulJson { [pscustomobject]@{ name = 'quota' } } -ParameterFilter { $ArgumentList[0] -eq 'extension' }
            Mock Invoke-UsefulJson { [pscustomobject]@{ properties = @{ limit = @{ value = 10 } } } } -ParameterFilter { $ArgumentList[0] -eq 'quota' }
            (Resize-AzureQuotas -SubscriptionId fixture -Locations eastus -Type Compute -Family family -Quota 5 -Confirm:$false).Status | Should -Be 'Unchanged'
            Resize-AzureQuotas -SubscriptionId fixture -Locations eastus -Type Compute -Family family -Quota 20 -WhatIf
            Should -Invoke Invoke-UsefulNative -Times 0
        }

        It 'stops .NET tests after a failed build' {
            Mock Invoke-UsefulNative { throw 'fixture build failure' } -ParameterFilter { $ArgumentList[0] -eq 'build' }
            { Invoke-DotNetCheck -Path $TestDrive } | Should -Throw '*fixture build failure*'
            Should -Invoke Invoke-UsefulNative -Times 0 -ParameterFilter { $ArgumentList[0] -eq 'test' }
        }

        It 'passes architecture consistently to .NET build and test' {
            $result = @(Invoke-DotNetCheck -Path $TestDrive -Architecture arm64 -Restore -LockedMode)
            $result.Count | Should -Be 2
            Should -Invoke Invoke-UsefulNative -Times 2 -ParameterFilter { '--arch' -in $ArgumentList -and 'arm64' -in $ArgumentList }
            Should -Invoke Invoke-UsefulNative -Times 1 -ParameterFilter { '-p:RestoreLockedMode=true' -in $ArgumentList }
        }

        It 'refuses Python extra removal and never activates an environment' {
            { Update-PythonEnvironmentPackages -Path $TestDrive -RemoveExtras } | Should -Throw '*transitive*'
            New-PythonEnvironment -Path $TestDrive -WhatIf
            Should -Invoke Invoke-UsefulNative -Times 0
        }

        It 'uses the project Python interpreter and requirements path as literal arguments' {
            $venv = if ($IsWindows) { '.venv\Scripts' } else { '.venv/bin' }
            $interpreterName = if ($IsWindows) { 'python.exe' } else { 'python' }
            $folder = Join-Path $TestDrive $venv
            $null = New-Item -ItemType Directory -Path $folder -Force
            $interpreter = Join-Path $folder $interpreterName
            $null = New-Item -ItemType File -Path $interpreter -Force
            $requirements = Join-Path $TestDrive 'requirements file.txt'
            Set-Content -LiteralPath $requirements -Value 'fixture==1.0'
            $result = Update-PythonEnvironmentPackages -Path $TestDrive -Requirements 'requirements file.txt' -RequireHashes
            $result.Python | Should -Be $interpreter
            Should -Invoke Invoke-UsefulNative -Times 1 -ParameterFilter {
                $FilePath -eq $interpreter -and $requirements -in $ArgumentList -and '--require-hashes' -in $ArgumentList
            }
        }
    }
}

InModuleScope UsefulScripts {
    Describe 'Node project checks' {
        BeforeEach {
            $nodePath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $nodePath
            Set-Content -LiteralPath (Join-Path $nodePath 'package.json') -Value '{"name":"fixture","scripts":{"build":"echo build","test":"echo test"}}'
            Set-Content -LiteralPath (Join-Path $nodePath 'package-lock.json') -Value '{}'
            Mock Invoke-UsefulNative { @() }
        }

        It 'runs npm ci with lifecycle scripts disabled and then required scripts' {
            $result = @(Invoke-NodeCheck -Path $nodePath -Restore)
            $result.Step | Should -Be @('npm-ci', 'npm-build', 'npm-test')
            Should -Invoke Invoke-UsefulNative -Times 1 -ParameterFilter { $ArgumentList[0] -eq 'ci' -and '--ignore-scripts' -in $ArgumentList }
        }

        It 'allows lifecycle installation only through the explicit switch' {
            $null = Invoke-NodeCheck -Path $nodePath -Restore -AllowInstallScripts
            Should -Invoke Invoke-UsefulNative -Times 1 -ParameterFilter { $ArgumentList[0] -eq 'ci' -and '--ignore-scripts' -notin $ArgumentList }
        }

        It 'rejects missing scripts and competing lockfiles before executing commands' {
            { Invoke-NodeCheck -Path $nodePath -Script missing } | Should -Throw '*not defined*'
            Set-Content -LiteralPath (Join-Path $nodePath 'pnpm-lock.yaml') -Value 'fixture'
            { Invoke-NodeCheck -Path $nodePath } | Should -Throw '*npm only*'
            Should -Invoke Invoke-UsefulNative -Times 0
        }

        It 'has no execution side effects under WhatIf' {
            Invoke-NodeCheck -Path $nodePath -Restore -WhatIf
            Should -Invoke Invoke-UsefulNative -Times 0
        }
    }
}
