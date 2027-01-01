@{
    RootModule        = 'UsefulScripts.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = 'b3c2d5e9-0f9d-4c4a-9d2d-b2f0a0c4a9c1'
    Author            = 'James Croft'
    CompanyName       = 'James Croft'
    Copyright         = "(c) 2025 James Croft. All rights reserved."
    Description       = 'Safe, discoverable developer workflows for interactive PowerShell, agents and CI.'
    PowerShellVersion = '7.4'
    CompatiblePSEditions = @('Core')

    FunctionsToExport = @(
        'Get-UsefulScriptInfo', 'Get-UsefulScriptCommand', 'Test-UsefulScriptDependency', 'Install-UsefulScriptDependency',
        'Find-GitRepository', 'Get-GitRepositoryStatus', 'Get-AllGitRepos', 'Sync-AllGitRepos',
        'Set-GitConfig', 'Update-GitIndex', 'Undo-GitCommit', 'Remove-GitBranches',
        'New-GitBranch', 'New-GitWorktree', 'Merge-GitBranch', 'Merge-GitMain',
        'Set-AzureSubscription', 'Register-AzureCoreProviders', 'Get-AzureQuota', 'Show-AzureQuotas', 'Resize-AzureQuotas',
        'Remove-FailedKubernetesPods', 'Test-AzureDeployment',
        'Get-BuildVersion', 'Invoke-DeveloperCheck', 'Export-UsefulScriptsModule',
        'Reset-Docker', 'Invoke-ContainerBuild', 'Get-ContainerContext',
        'Add-DbMigration', 'Inspect-NuGetPackage', 'Invoke-DotNetCheck',
        'Convert-JSONL2CSV', 'Read-JsonLines', 'Write-JsonLines',
        'New-PythonEnvironment', 'Restart-PythonEnvironment', 'Find-PythonDependencyIssues', 'Update-PythonEnvironmentPackages',
        'Invoke-NodeCheck', 'Get-NodeProject',
        'Get-DeveloperEnvironment', 'Get-BinaryArchitecture'
    )
    AliasesToExport = @('gitget', 'gitsync', 'gitundo', 'gitprune', 'gitupdate', 'gitworktree', 'resetdocker', 'pyenv', 'pyrestart', 'pydeps', 'pyreconcile')
    CmdletsToExport   = @()
    VariablesToExport = @()

    PrivateData       = @{
        PSData = @{
            Tags         = @('utility', 'devops', 'git', 'azure', 'docker', 'dotnet', 'python', 'json', 'node', 'arm64', 'agents')
            LicenseUri   = 'https://raw.githubusercontent.com/jamesmcroft/useful-scripts/main/LICENSE'
            ProjectUri   = 'https://github.com/jamesmcroft/useful-scripts'
            ReleaseNotes = 'v1 overhaul: PowerShell 7.4+, safe defaults, structured output, explicit dependencies, cross-platform workflows. See docs/MIGRATION.md.'
        }
    }
}
