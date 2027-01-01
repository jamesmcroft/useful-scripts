# Python workflows

```powershell
$environment = New-PythonEnvironment -Path .
& $environment.Python -m unittest discover
New-PythonEnvironment -InstallRequirements -RequireHashes -WhatIf
Update-PythonEnvironmentPackages -Requirements requirements.lock -RequireHashes
Find-PythonDependencyIssues
Restart-PythonEnvironment
```

All project operations use `.venv/Scripts/python.exe` on Windows or `.venv/bin/python` elsewhere, never bare `pip` or an unrelated global environment. Creating a venv requires `python` on Windows or `python3` on Unix on PATH (or `-Python` with a specific interpreter). Dependency discovery uses the same platform-aware default. Explicit interpreter paths are resolved literally, including bracketed folders. Existing valid environments are reused; malformed existing directories fail rather than being removed/replaced.

Activation is **not performed**. Returned objects include the exact interpreter path, `Status = Ready`, `Activated = false`. This survives agents' separate shell processes and avoids changing the user's PATH/session. `Restart-PythonEnvironment` (`pyrestart`) is a compatibility name for resolving that interpreter, not resetting or deleting the environment. Activate manually in an interactive shell if desired.

Requirements installation is opt-in via `-InstallRequirements` during creation or the explicit update command. Missing files and pip errors terminate the operation. Pip installation is noninteractive, followed by `pip check`; use `-RequireHashes` with a complete hash-pinned lockfile for CI. Package installation/build backends can execute code. Environment creation and installs support `-WhatIf`; no tooling is installed at import. The locator requires `pyvenv.cfg`, and every pip invocation includes `--require-virtualenv`, so a damaged environment cannot fall back to installing packages into the base interpreter.

Diagnostics runs `pip check` then returns `pip list --outdated --format=json` package objects. Outdated discovery contacts configured package indexes; conflicts fail rather than looking like a clean report.

`-RemoveExtras` deliberately errors **before any install or uninstall**. A textual requirements list cannot safely classify transitive dependencies, includes, markers, extras, editable/VCS sources or normalized package names. Use an explicitly installed [uv](https://docs.astral.sh/uv/) `uv sync --locked` or [pip-tools](https://pip-tools.readthedocs.io/) `pip-sync` with a reviewed lockfile for exact reconciliation; this repository no longer reinvents their resolver.

Legacy aliases remain `pyenv`, `pyrestart`, `pydeps`, `pyreconcile`.
