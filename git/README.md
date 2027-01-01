# Git workflows

Load `UsefulScripts\UsefulScripts.psd1`. Git is required only when executing a Git workflow; repository discovery itself is filesystem-only.

```powershell
Find-GitRepository -Path C:\src -Depth 2
Get-GitRepositoryStatus -Path C:\src\app
Get-AllGitRepos -Path C:\src -WhatIf
Sync-AllGitRepos -Path C:\src
Set-GitConfig -Path C:\src -GitConfig @{ user = 'Example'; email = 'dev@example.invalid' }
```

Discovery includes `.git` directories **and files** (linked worktrees/submodules), includes the root when it is a repository, and stops descending there. Depth is the number of directory levels below the root. Dependency/build directories and directory symlinks are skipped. Errors accessing directories are not hidden. Paths are literal; the caller's location is preserved. Batch workflows stop on the first failure; earlier repositories may already have completed.

`Get-AllGitRepos` (`gitget`) retains its legacy name but **fetches**: one `fetch --all --prune` per discovered checkout, without force-updating tags. `Sync-AllGitRepos` (`gitsync`) refuses dirty/detached checkouts, requires upstreams and uses `pull --ff-only`. Neither command stages, commits or stashes changes. `Get-GitRepositoryStatus` requires an initial commit and returns `Path`, `Branch`, `Detached`, `Commit`, `Dirty` and porcelain `Changes`.

## Branch and worktree workflows

```powershell
New-GitBranch -Branch feature/example -Path C:\src\app -WhatIf
New-GitBranch -Branch feature/example -Path C:\src\app -Publish
New-GitWorktree -Branch feature/isolated -Path C:\src\app
Merge-GitBranch -Branch main -Path C:\src\app
Merge-GitMain -Path C:\src\app
```

Branch creation fetches the explicit remote/base (defaults `origin`/`main`), creates from the fetched commit, and does not change local `main`. Publishing is **opt-in**. `Merge-GitBranch` fetches and merges that commit into the current clean, attached branch without switching branches. Merge conflicts throw and remain for manual resolution; there is no automatic abort, force push or hidden stash.

`New-GitWorktree` (`gitworktree`) preserves its string-path result and sibling `<original-repo>-worktrees/<branch-with-slashes-replaced>` layout. It uses freshly fetched remote `main`, never a stale local ref; use `-MainBranch` and `-Remote` for other bases. Existing branches/paths and folder-name collisions are rejected. The source checkout, its changes and caller location remain untouched; nothing is pushed. `-WhatIf` validates local state without fetching or creating anything.

## Explicit high-impact operations

```powershell
Undo-GitCommit -WhatIf                  # gitundo: soft reset; retains ALL file content
Remove-GitBranches -BaseBranch main -WhatIf  # gitprune
Remove-GitBranches -BaseBranch main -DryRun  # structured candidate objects
Update-GitIndex -Path C:\src\app -WhatIf
```

Undo uses `reset --soft HEAD~1`, never `--hard`. Use it for **unpublished history**; use standard `git revert` to undo a published change. Initial commits cannot be undone by this helper.

Cleanup uses existing local merged state and does **not** fetch implicitly. Fetch first when needed. It protects the requested base, main/master/develop by default, and branches checked out in **any** linked worktree. There is no guessed fallback from `main` to `master`; a missing base is an error. Deletion uses `branch -d`. Candidates are literal refs under `refs/heads/`, so detached HEAD displays and tag name collisions cannot become deletion targets. Ancestry is rechecked against the selected base immediately before deletion. Process-local upstream overrides make Git's own `branch -d` use that same base, retaining Git's worktree/ref checks even when the current checkout or a candidate's stored upstream is behind. Stored configuration is unchanged. This requires Git 2.31+ (`--config-env` support). The legacy first positional argument is still the base branch: `gitprune master -Path C:\src\project -DryRun`.

`Update-GitIndex` is retained only for intentionally reapplying ignore rules. It rebuilds the index and stages **all** working changes across discovered repositories; preview and inspect carefully. Use standard `git add` for everyday staging.
