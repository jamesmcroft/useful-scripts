BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\UsefulScripts\UsefulScripts.psd1') -Force -DisableNameChecking
    function Invoke-FixtureGit {
        param([string[]]$Arguments)
        $output = & git @Arguments 2>&1
        if ($LASTEXITCODE -ne 0) { throw "$output" }
        $output
    }
}

Describe 'Safe Git workflows' {
    BeforeEach {
        $fixture = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $fixture
        $repo = Join-Path $fixture 'repo with spaces'
        $null = Invoke-FixtureGit @('init', '--initial-branch=main', $repo)
        $null = Invoke-FixtureGit @('-C', $repo, 'config', 'user.name', 'Fixture')
        $null = Invoke-FixtureGit @('-C', $repo, 'config', 'user.email', 'fixture@example.invalid')
        $null = Invoke-FixtureGit @('-C', $repo, 'config', 'commit.gpgSign', 'false')
        Set-Content -LiteralPath (Join-Path $repo 'file.txt') -Value 'initial'
        $null = Invoke-FixtureGit @('-C', $repo, 'add', '.')
        $null = Invoke-FixtureGit @('-C', $repo, 'commit', '-m', 'initial')
    }

    AfterAll {
        Get-ChildItem -LiteralPath $TestDrive -Recurse -Force -File | ForEach-Object { $_.IsReadOnly = $false }
    }

    It 'discovers normal repositories and linked worktrees without entering dependency directories' {
        $linked = Join-Path $fixture 'linked'
        $null = Invoke-FixtureGit @('-C', $repo, 'worktree', 'add', '-b', 'linked', $linked)
        $ignored = Join-Path $fixture 'node_modules\ignored'
        $null = New-Item -ItemType Directory -Path $ignored
        $null = Invoke-FixtureGit @('init', $ignored)
        $found = @(Find-GitRepository $fixture)
        $found.Count | Should -Be 2
        $found.Path | Should -Contain $linked
        $found.Path | Should -Contain $repo
        (Find-GitRepository $repo).Path | Should -Be $repo
    }

    It 'undoes a commit without losing staged or working-tree content' {
        Set-Content -LiteralPath (Join-Path $repo 'file.txt') -Value 'second'
        $null = Invoke-FixtureGit @('-C', $repo, 'commit', '-am', 'second')
        Set-Content -LiteralPath (Join-Path $repo 'extra.txt') -Value 'keep me'
        $null = Undo-GitCommit -Path $repo -Confirm:$false
        (Invoke-FixtureGit @('-C', $repo, 'log', '-1', '--format=%s')) | Should -Be 'initial'
        Get-Content -LiteralPath (Join-Path $repo 'file.txt') | Should -Be 'second'
        Get-Content -LiteralPath (Join-Path $repo 'extra.txt') | Should -Be 'keep me'
        @(Invoke-FixtureGit @('-C', $repo, 'diff', '--cached', '--name-only')) | Should -Contain 'file.txt'
    }

    It 'protects branches checked out in other worktrees and the requested base' {
        $linked = Join-Path $fixture 'linked'
        $null = Invoke-FixtureGit @('-C', $repo, 'worktree', 'add', '-b', 'linked', $linked)
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', 'merged')
        $candidates = @(Remove-GitBranches -Path $repo -DryRun)
        $candidates.Count | Should -Be 1
        $candidates[0].Branch | Should -Be 'merged'
        $result = Remove-GitBranches -Path $repo -Confirm:$false
        $result.Branch | Should -Be 'merged'
        $branches = @(Invoke-FixtureGit @('-C', $repo, 'branch', '--format=%(refname:short)'))
        $branches | Should -Contain 'main'
        $branches | Should -Contain 'linked'
        $branches | Should -Not -Contain 'merged'
    }

    It 'uses literal local branch names despite tag collisions or a detached HEAD' {
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', 'collision')
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', 'heads/collision')
        $null = Invoke-FixtureGit @('-C', $repo, 'tag', 'collision')
        $null = Invoke-FixtureGit @('-C', $repo, 'switch', '--detach')
        $candidates = @(Remove-GitBranches -Path $repo -ProtectedBranches @('main', 'heads/collision') -DryRun)
        $candidates.Count | Should -Be 1
        $candidates[0].Branch | Should -BeExactly 'collision'
        $result = Remove-GitBranches -Path $repo -ProtectedBranches @('main', 'heads/collision') -Confirm:$false
        $result.Branch | Should -BeExactly 'collision'
        $refs = @(Invoke-FixtureGit @('-C', $repo, 'for-each-ref', '--format=%(refname)'))
        $refs | Should -Not -Contain 'refs/heads/collision'
        $refs | Should -Contain 'refs/heads/heads/collision'
        $refs | Should -Contain 'refs/tags/collision'
    }

    It 'safely deletes branches merged into the selected base even when HEAD or their upstream is behind' {
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', 'behind')
        $null = Invoke-FixtureGit @('-C', $repo, 'commit', '--allow-empty', '-m', 'base advance')
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', 'merged=topic')
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', '--set-upstream-to=behind', 'merged=topic')
        $null = Invoke-FixtureGit @('-C', $repo, 'switch', 'behind')
        $candidates = @(Remove-GitBranches -Path $repo -DryRun)
        $candidates.Branch | Should -Contain 'merged=topic'
        (Remove-GitBranches -Path $repo -Confirm:$false).Branch | Should -BeExactly 'merged=topic'
        (Invoke-FixtureGit @('-C', $repo, 'branch', '--show-current')) | Should -Be 'behind'
        @(Invoke-FixtureGit @('-C', $repo, 'for-each-ref', '--format=%(refname)', 'refs/heads/')) | Should -Not -Contain 'refs/heads/merged=topic'
    }

    It 'preserves the base branch as the first positional argument of gitprune' {
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', '-m', 'main', 'master')
        $null = Invoke-FixtureGit @('-C', $repo, 'branch', 'merged')
        $candidates = @(gitprune master -Path $repo -DryRun)
        $candidates.Count | Should -Be 1
        $candidates[0].Branch | Should -BeExactly 'merged'
    }

    It 'does not mutate undo or pruning state during previews' {
        $before = Invoke-FixtureGit @('-C', $repo, 'rev-parse', 'HEAD')
        $null = Invoke-FixtureGit @('-C', $repo, 'commit', '--allow-empty', '-m', 'second')
        $second = Invoke-FixtureGit @('-C', $repo, 'rev-parse', 'HEAD')
        Undo-GitCommit -Path $repo -WhatIf
        (Invoke-FixtureGit @('-C', $repo, 'rev-parse', 'HEAD')) | Should -Be $second
        $second | Should -Not -Be $before
    }

    It 'sets identity without changing the caller location' {
        $before = (Get-Location).Path
        $null = Set-GitConfig -GitConfig @{ user = 'Local Fixture'; email = 'local@example.invalid' } -Path $repo
        (Get-Location).Path | Should -Be $before
        (Invoke-FixtureGit @('-C', $repo, 'config', '--local', 'user.name')) | Should -Be 'Local Fixture'
    }

    It 'stops on missing upstream instead of reporting sync success' {
        { Sync-AllGitRepos -Path $repo } | Should -Throw '*exit code*'
    }

    It 'creates from remote main without publishing and merges without moving local main' {
        $remote = Join-Path $fixture 'remote.git'
        $null = Invoke-FixtureGit @('init', '--bare', '--initial-branch=main', $remote)
        $null = Invoke-FixtureGit @('-C', $repo, 'remote', 'add', 'origin', $remote)
        $null = Invoke-FixtureGit @('-C', $repo, 'push', '-u', 'origin', 'main')
        $original = Invoke-FixtureGit @('-C', $repo, 'rev-parse', 'main')

        (New-GitBranch -Path $repo -Branch feature/new).Branch | Should -Be 'feature/new'
        $remoteBranches = @(Invoke-FixtureGit @('--git-dir', $remote, 'for-each-ref', '--format=%(refname:short)', 'refs/heads'))
        $remoteBranches | Should -Be @('main')

        $seed = Join-Path $fixture 'seed'
        $null = Invoke-FixtureGit @('clone', $remote, $seed)
        $null = Invoke-FixtureGit @('-C', $seed, 'config', 'user.name', 'Fixture')
        $null = Invoke-FixtureGit @('-C', $seed, 'config', 'user.email', 'fixture@example.invalid')
        $null = Invoke-FixtureGit @('-C', $seed, 'config', 'commit.gpgSign', 'false')
        $null = Invoke-FixtureGit @('-C', $seed, 'commit', '--allow-empty', '-m', 'remote advance')
        $null = Invoke-FixtureGit @('-C', $seed, 'push')
        $latest = Invoke-FixtureGit @('-C', $seed, 'rev-parse', 'HEAD')

        $result = Merge-GitMain -Path $repo
        $result.Branch | Should -Be 'feature/new'
        $result.Commit | Should -Be $latest
        (Invoke-FixtureGit @('-C', $repo, 'rev-parse', 'main')) | Should -Be $original
        (New-GitBranch -Path $repo -Branch feature/published -Publish).Branch | Should -Be 'feature/published'
        @(Invoke-FixtureGit @('--git-dir', $remote, 'for-each-ref', '--format=%(refname:short)', 'refs/heads')) | Should -Contain 'feature/published'
    }
}
