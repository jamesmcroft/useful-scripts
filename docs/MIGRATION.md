# Migrating from 0.1 to 1.0

This release intentionally changes unsafe defaults and requires **PowerShell 7.4+**. Keep an old checkout if Windows PowerShell 5.1 remains a hard requirement.

| Previous behavior | v1 replacement/action |
| --- | --- |
| Recursive import of arbitrary sibling `.psm1` files, hidden import failures | Fixed domain list, explicit manifest exports, fail-fast import |
| Copy just `UsefulScripts` and lose sibling implementations | Run `Export-UsefulScriptsModule`, then install the resulting standalone folder |
| Individually import most domain `.psm1` files | Import the main manifest; domains are consolidated `.ps1` implementation files |
| `Get-AllGitRepos` misses worktrees/nonhidden `.git` and force-fetches tags | Shared bounded discovery, worktree support, one non-forced fetch per checkout |
| Batch helpers change working directory or leave it pushed | Literal `git -C` paths and protected native working-directory scopes |
| `gitsync` may create pull merges | Clean attached checkout and upstream required; fast-forward only |
| `New-GitBranch` updates local main and always publishes | Creates from fetched base; add `-Publish` explicitly |
| `Merge-GitBranch` changes checkout and pulls local branches | Fetch/merge a remote branch directly into the current clean branch |
| `gitundo` loses working files via hard reset | Confirmation-gated **soft** reset; no hard-reset option |
| Branch pruning fetches and silently falls back to master | Explicit local base required; no implicit network call; protects all worktrees |
| Index rebuild silently stages everything | High-impact confirmation plus preview; still stages everything if approved |
| Most native failures continue or print success | Terminating errors; subsequent workflow steps do not run |
| `Show-AzureQuotas` returns formatting records and installs extensions | Object-returning `Get-AzureQuota`/compatibility wrapper; extension installed manually |
| Azure workflows change shared default subscription | Explicit `--subscription`; only `Set-AzureSubscription` changes the default |
| Provider registration implicitly registers dozens of services | Minimal documented defaults, explicit provider selection |
| Quota workflow shares duplicated scriptblocks across runspaces | One provider map; reliable serial requests, increase-only, `Submitted` status |
| Pod cleanup silently spans all namespaces/current context | Mandatory `-Context`, namespace default; explicit `-AllNamespaces` and confirmation |
| AKS helper rotates a shared credential and passes a secret to a process | Removed; follow managed-identity/approved Azure CLI procedures |
| `resetdocker` deletes disks, stops unrelated WSL/processes | Supported Docker Desktop restart, confirmed, no data deletion |
| NuGet inspector has broken quoting, hides failures, public fallback | Valid XML, isolated single restore, explicit HTTPS feeds, local nupkg mode, object output |
| JSONL errors skipped by default, growing arrays, CSV loses extra fields | Strict streaming object reader; optional warning-based skip; two-pass union schema |
| JSONL-to-CSV stdout omits header | Header included; pipe directly to `ConvertFrom-Csv` |
| Existing CSV overwritten | New-file-only output; choose a fresh path |
| Version parser accepts substrings, invents default, corrupts metadata | Strict SemVer/tag parsing, preserves `+metadata`, errors on invalid input |
| `pyenv` activates implicitly and installs requirements | Returns interpreter; pass `-InstallRequirements` to install |
| Python helpers mutate session activation or use global pip | Explicit project `.venv` interpreter on Windows/Unix |
| `pyrestart` deactivates/activates through nonexistent scripts | Resolves existing interpreter without touching caller state |
| `pyreconcile -RemoveExtras` removes inferred transitive dependencies | Switch errors before mutation; use uv/pip-tools lockfile sync |

Existing command names and aliases remain unless explicitly removed above. Unapproved legacy verbs (`Sync`, `Undo`, `Inspect`) are retained for profile compatibility, so PowerShell can warn about them on import. Use `-DisableNameChecking` if that warning is unwanted; private functions are not exported.

For automation, update output consumers to accept objects, handle terminating errors and avoid parameterless high-impact operations. Use `-WhatIf` first; `-Confirm:$false` is appropriate only after a human/policy has approved the exact operation. The module does not interpret an agent invoking it as blanket approval.
