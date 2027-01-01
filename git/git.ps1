function Find-GitRepository {
    <#
    .SYNOPSIS
    Finds repositories and linked worktrees without descending into repositories or dependency trees.
    #>
    [CmdletBinding()]
    param([string]$Path = '.', [ValidateRange(0, 100)][int]$Depth = 2)
    $root = Resolve-UsefulDirectory $Path
    $queue = [Collections.Generic.Queue[object]]::new()
    $queue.Enqueue(@{ Path = $root; Depth = 0 })
    while ($queue.Count) {
        $entry = $queue.Dequeue()
        if (Test-Path -LiteralPath (Join-Path $entry.Path '.git')) {
            [pscustomobject]@{ Name = Split-Path $entry.Path -Leaf; Path = $entry.Path }
            continue
        }
        if ($entry.Depth -ge $Depth) { continue }
        foreach ($directory in Get-ChildItem -LiteralPath $entry.Path -Directory -Force -ErrorAction Stop) {
            if ($directory.Name -in @('.git', 'node_modules', '.venv', 'venv', 'bin', 'obj') -or
                ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $queue.Enqueue(@{ Path = $directory.FullName; Depth = $entry.Depth + 1 })
        }
    }
}

function Get-GitRepositoryStatus {
    <#
    .SYNOPSIS
    Returns branch, commit and dirty state without refreshing or changing the checkout.
    #>
    [CmdletBinding()]
    param([string]$Path = '.')
    $root = (Invoke-UsefulNative git @('-C', (Resolve-UsefulDirectory $Path), 'rev-parse', '--show-toplevel')) -join ''
    $branch = (Invoke-UsefulNative git @('-C', $root, 'branch', '--show-current')) -join ''
    $changes = @(Invoke-UsefulNative git @('--no-optional-locks', '-C', $root, 'status', '--porcelain=v1', '--untracked-files=normal'))
    [pscustomobject]@{
        Path = $root
        Branch = $branch
        Detached = [string]::IsNullOrEmpty($branch)
        Commit = (Invoke-UsefulNative git @('-C', $root, 'rev-parse', '--verify', 'HEAD')) -join ''
        Dirty = $changes.Count -gt 0
        Changes = $changes
    }
}

function Get-AllGitRepos {
    <#
    .SYNOPSIS
    Fetches each discovered repository once, pruning remote refs without force-updating tags.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path = '.', [ValidateRange(0, 100)][int]$Depth = 2)
    foreach ($repo in Find-GitRepository -Path $Path -Depth $Depth) {
        if ($PSCmdlet.ShouldProcess($repo.Path, 'Fetch and prune remote references')) {
            $null = Invoke-UsefulNative git @('-C', $repo.Path, 'fetch', '--all', '--prune')
            [pscustomobject]@{ Path = $repo.Path; Status = 'Fetched' }
        }
    }
}

function Sync-AllGitRepos {
    <#
    .SYNOPSIS
    Fast-forward pulls clean, attached repositories; stops on the first failure.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path = '.', [ValidateRange(0, 100)][int]$Depth = 2)
    foreach ($repo in Find-GitRepository -Path $Path -Depth $Depth) {
        $status = Get-GitRepositoryStatus $repo.Path
        if ($status.Dirty -or $status.Detached) { throw "Repository '$($repo.Path)' must be clean and on a branch." }
        if ($PSCmdlet.ShouldProcess($repo.Path, 'Pull upstream using fast-forward only')) {
            $null = Invoke-UsefulNative git @('-C', $repo.Path, 'pull', '--ff-only')
            [pscustomobject]@{ Path = $repo.Path; Status = 'Synced' }
        }
    }
}

function Set-GitConfig {
    <#
    .SYNOPSIS
    Sets repository-local user.name and user.email in discovered repositories.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][object]$GitConfig,
        [string]$Path = '.',
        [ValidateRange(0, 100)][int]$Depth = 2
    )
    if ([string]::IsNullOrWhiteSpace($GitConfig.user) -or [string]::IsNullOrWhiteSpace($GitConfig.email)) {
        throw 'GitConfig must contain nonempty user and email properties.'
    }
    foreach ($repo in Find-GitRepository -Path $Path -Depth $Depth) {
        if ($PSCmdlet.ShouldProcess($repo.Path, 'Set local Git identity')) {
            $null = Invoke-UsefulNative git @('-C', $repo.Path, 'config', '--local', 'user.name', [string]$GitConfig.user)
            $null = Invoke-UsefulNative git @('-C', $repo.Path, 'config', '--local', 'user.email', [string]$GitConfig.email)
            [pscustomobject]@{ Path = $repo.Path; Status = 'Configured' }
        }
    }
}

function Update-GitIndex {
    <#
    .SYNOPSIS
    Reapplies ignore rules and stages all changes after explicit confirmation.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([string]$Path = '.', [ValidateRange(0, 100)][int]$Depth = 2)
    foreach ($repo in Find-GitRepository -Path $Path -Depth $Depth) {
        if ($PSCmdlet.ShouldProcess($repo.Path, 'Rebuild Git index and stage ALL changes')) {
            $null = Invoke-UsefulNative git @('-C', $repo.Path, 'rm', '-r', '--cached', '--ignore-unmatch', '--', '.')
            $null = Invoke-UsefulNative git @('-C', $repo.Path, 'add', '--all', '--', '.')
            [pscustomobject]@{ Path = $repo.Path; Status = 'Staged' }
        }
    }
}

function Undo-GitCommit {
    <#
    .SYNOPSIS
    Undoes one local commit while preserving staged and working-tree changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([string]$Path = '.')
    $root = (Get-GitRepositoryStatus $Path).Path
    $null = Invoke-UsefulNative git @('-C', $root, 'rev-parse', '--verify', 'HEAD~1')
    if ($PSCmdlet.ShouldProcess($root, 'Soft-reset HEAD to HEAD~1; do not use on published history')) {
        $null = Invoke-UsefulNative git @('-C', $root, 'reset', '--soft', 'HEAD~1')
        Get-GitRepositoryStatus $root
    }
}

function Remove-GitBranches {
    <#
    .SYNOPSIS
    Deletes only local merged branches not protected or checked out in any worktree.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [ValidateNotNullOrEmpty()][string]$BaseBranch = 'main',
        [string[]]$ProtectedBranches = @('main', 'master', 'develop'),
        [switch]$DryRun,
        [string]$Path = '.'
    )
    $root = (Get-GitRepositoryStatus $Path).Path
    $null = Invoke-UsefulNative git @('-C', $root, 'check-ref-format', "refs/heads/$BaseBranch")
    $null = Invoke-UsefulNative git @('-C', $root, 'rev-parse', '--verify', "refs/heads/$BaseBranch")
    $worktrees = @(Invoke-UsefulNative git @('-C', $root, 'worktree', 'list', '--porcelain'))
    $checkedOut = @($worktrees | Where-Object { $_.StartsWith('branch refs/heads/') } | ForEach-Object { $_.Substring(18) })
    foreach ($reference in Invoke-UsefulNative git @('-C', $root, 'for-each-ref', '--format=%(refname)', '--merged', "refs/heads/$BaseBranch", 'refs/heads/')) {
        $branch = $reference.Substring('refs/heads/'.Length)
        if ($branch -in ($ProtectedBranches + $checkedOut + @($BaseBranch))) { continue }
        if ($DryRun) {
            [pscustomobject]@{ Branch = $branch; Status = 'WouldRemove' }
        } elseif ($PSCmdlet.ShouldProcess("$root : $branch", 'Delete merged local branch')) {
            $null = Invoke-UsefulNative git @('-C', $root, 'merge-base', '--is-ancestor', $reference, "refs/heads/$BaseBranch")
            # Select the explicit local base for Git's own safe-delete check without
            # changing stored upstream config or bypassing Git's worktree/ref checks.
            # branch.merge is multi-valued: appending a new value does not replace
            # an existing upstream. Map its first source through an isolated remote.
            $merges = @(Invoke-UsefulNative git @('-C', $root, 'config', '--get-all', "branch.$branch.merge") -SuccessExitCode @(0, 1))
            $mergeSource = if ($merges.Count) { $merges[0] } else { "refs/heads/$BaseBranch" }
            $remote = 'useful-prune-' + [guid]::NewGuid().ToString('N')
            $environment = @{
                USEFUL_GIT_PRUNE_REMOTE = $remote
                USEFUL_GIT_PRUNE_MERGE = "refs/heads/$BaseBranch"
                USEFUL_GIT_PRUNE_FETCH = "+${mergeSource}:refs/heads/$BaseBranch"
            }
            $null = Invoke-UsefulNative git @('-C', $root,
                "--config-env=branch.$branch.remote=USEFUL_GIT_PRUNE_REMOTE",
                "--config-env=branch.$branch.merge=USEFUL_GIT_PRUNE_MERGE",
                "--config-env=remote.$remote.fetch=USEFUL_GIT_PRUNE_FETCH",
                'branch', '-d', '--', $branch) -Environment $environment
            [pscustomobject]@{ Branch = $branch; Status = 'Removed' }
        }
    }
}

function New-GitBranch {
    <#
    .SYNOPSIS
    Creates a local branch from a freshly fetched remote base; publishing is opt-in.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Branch,
        [string]$Path = '.',
        [ValidateNotNullOrEmpty()][string]$MainBranch = 'main',
        [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._/-]*$')][string]$Remote = 'origin',
        [switch]$Publish
    )
    $status = Get-GitRepositoryStatus $Path
    if ($status.Dirty) { throw 'Commit or stash changes before switching branches.' }
    $validated = (Invoke-UsefulNative git @('check-ref-format', '--branch', $Branch)) -join ''
    if ($validated -cne $Branch) { throw 'Specify a literal branch name, not a checkout expression.' }
    $null = Invoke-UsefulNative git @('check-ref-format', "refs/heads/$MainBranch")
    if ($PSCmdlet.ShouldProcess($status.Path, "Fetch $Remote/$MainBranch and switch to new branch $Branch (publish: $Publish)")) {
        $null = Invoke-UsefulNative git @('-C', $status.Path, 'fetch', '--', $Remote, "refs/heads/$MainBranch")
        $commit = (Invoke-UsefulNative git @('-C', $status.Path, 'rev-parse', '--verify', 'FETCH_HEAD^{commit}')) -join ''
        $null = Invoke-UsefulNative git @('-C', $status.Path, 'switch', '--no-track', '-c', $Branch, $commit)
        if ($Publish) { $null = Invoke-UsefulNative git @('-C', $status.Path, 'push', '--set-upstream', '--', $Remote, $Branch) }
        Get-GitRepositoryStatus $status.Path
    }
}

function Merge-GitBranch {
    <#
    .SYNOPSIS
    Fetches a remote branch and merges its fetched commit into the current clean branch.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Branch,
        [string]$Path = '.',
        [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._/-]*$')][string]$Remote = 'origin'
    )
    $status = Get-GitRepositoryStatus $Path
    if ($status.Dirty -or $status.Detached) { throw 'Merge requires a clean checkout on a branch.' }
    $null = Invoke-UsefulNative git @('check-ref-format', "refs/heads/$Branch")
    if ($PSCmdlet.ShouldProcess($status.Path, "Fetch and merge $Remote/$Branch into $($status.Branch)")) {
        $null = Invoke-UsefulNative git @('-C', $status.Path, 'fetch', '--', $Remote, "refs/heads/$Branch")
        $commit = (Invoke-UsefulNative git @('-C', $status.Path, 'rev-parse', '--verify', 'FETCH_HEAD^{commit}')) -join ''
        $null = Invoke-UsefulNative git @('-C', $status.Path, 'merge', '--no-edit', $commit)
        Get-GitRepositoryStatus $status.Path
    }
}

function Merge-GitMain {
    <#
    .SYNOPSIS
    Merges freshly fetched origin/main into the current branch.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path = '.')
    Merge-GitBranch -Branch main -Path $Path
}

Set-Alias gitget Get-AllGitRepos
Set-Alias gitsync Sync-AllGitRepos
Set-Alias gitundo Undo-GitCommit
Set-Alias gitprune Remove-GitBranches
Set-Alias gitupdate Merge-GitMain
