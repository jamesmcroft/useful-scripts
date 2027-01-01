# v1 audit and design

## Findings and chosen scope

The original repository was a useful profile collection, but not a dependable automation boundary. Native failures generally did not stop subsequent mutations. The loader recursively imported arbitrary sibling files and suppressed failures. Its documented copy-only installation omitted the actual implementations, wildcard exports did not describe autoloadable commands, and discovery queried all session commands. Several commands mixed console formatting with return values.

Every original workflow was reviewed. [Migration notes](MIGRATION.md) record the per-command disposition: retain and repair, consolidate, or remove with a standard replacement. The implementation uses one explicit file per domain and one private process/dependency boundary. The standalone worktree module is retained to preserve its existing direct-import contract and tests.

## Performance and reliability changes

| Area | Change and complexity |
| --- | --- |
| Profile startup | Fixed list of source files; no recursive walk, forced import per helper, external tool probes or command-table scan |
| Git batches | One bounded BFS discovery mechanism; skip dependencies/symlinks and repository descendants; one fetch per discovered checkout instead of two |
| Azure providers | One provider-list request instead of a show request for every namespace; register only missing providers |
| Azure quotas | Shared provider mapping; remove unsafe cross-runspace scriptblock use and global account switching |
| JSONL | Stream records; CSV uses two passes and O(schema + largest-record) memory instead of repeated array concatenation |
| EF arguments | One argument builder instead of nested duplicated native invocations |
| NuGet | One isolated restore, structured archive enumeration, no diagnostics retry or implicit public source |
| Python | Direct environment interpreter instead of repeated session activation and dependency guessing |

These are structural improvements, **not claimed benchmark results**. Serial Azure requests deliberately trade peak throughput for predictable scoped failures; the collection is small enough not to justify a custom runspace framework.

## New productivity workflows

The added workflows consolidate multi-command tasks rather than shadow every CLI: project checks (auto or explicit ecosystem), .NET ARM64 build/test, npm lockfile restore plus required phases, Azure deployment validation plus preview, Buildx with explicit platform/output, standalone module packaging, environment/emulation diagnostics, binary machine-header inspection, and JSONL ingestion/emission.

Do not reinvent `uv sync`, `pip-sync`, pnpm/yarn, `git revert`, Docker factory reset, Azure authentication or MSIX/signing/SDK management. Their supported tools are better interfaces and receive vendor fixes. Missing tools fail with guidance; a separate allowlisted Windows WinGet installer supports explicit approval, rather than making every workflow a package manager.

## Risk mitigations reviewed in the diff

Native arguments are passed as arrays, never evaluated as shell expressions. Windows batch shims are an exception to ordinary native argument handling: unsafe interpreter characters are rejected before launch rather than trusting `cmd.exe` to treat them literally. Actual native executables retain ordinary argument support. Filesystem inputs are literal. Native exit codes are checked, stderr stays out of JSON, and working directory/environment changes are restored in `finally`. Arguments are not echoed by our error wrapper, although tools may themselves emit sensitive data. Public output is object-oriented; process errors are terminating.

High-impact commands confirm; all target mutations support preview. No automatic elevation, login, extension installation, WSL shutdown, broad process termination, Docker disk deletion, credential rotation or hard reset remains. Git ignores no native failure, pruning respects linked worktrees, and Python no longer guesses which packages can safely be uninstalled.

NuGet restore XML uses attribute APIs, configured feeds have no hidden public fallback, local archive inspection does not execute content, extraction rejects existing targets and path traversal. It does not implement a general hostile archive sandbox or decompression quotas. CSV conversion preserves data and does not claim spreadsheet formula sanitization. NuGet versions also reject MSBuild expansion characters, pin literal versions as exact ranges, and accept an explicitly approved authenticated configuration while keeping selected restore sources restricted. JSON parsing preserves timestamp strings and array cardinality, including on PowerShell 7.4. Pip requires a real virtual environment in addition to the interpreter-path/configuration checks.

Project scripts/hooks/builds remain arbitrary code: explicit execution is not a sandbox. Install lifecycle scripts require a separate npm opt-in; dependency restores require explicit switches. Runtime package versions/hashes and execution permissions remain the caller's responsibility.

## Verification boundaries

Pester uses real temporary repositories, linked worktrees, native child processes, JSONL/CSV files, synthetic PE/ELF files and nupkg archives. Mutating cloud, registry, Docker and package-manager behavior is mocked. The runner parses source and checks selected correctness/security analyzer rules. CI targets Windows x64/ARM64, Linux and macOS; passing mocked tests does not establish live service compatibility.

There are no live Azure quota/deployment changes, registry pushes, machine-wide installs or Docker restarts in validation. Hardware ARM64 runtime behavior and authenticated integrations require separate approved environments.
