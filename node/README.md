# Node and npm

```powershell
Get-NodeProject
Invoke-NodeCheck -Restore -WhatIf
Invoke-NodeCheck -Restore -Script lint,build,test
Invoke-NodeCheck -Restore -AllowInstallScripts
```

Discovery reads `package.json`, declared `packageManager`, scripts and lockfiles
without running Node. Checks require npm and default to **required** build/test
scripts; missing scripts fail before execution, never `--if-present` success.
The discovery `Scripts` field is always an array, even for zero/one script.
Required script-name matching is case-sensitive, just like npm.
Use `-Script` for a project's actual required phases.

`-Restore` runs `npm ci` and therefore requires `package-lock.json` or
`npm-shrinkwrap.json`. It can replace `node_modules` and needs network/cache access.
Install lifecycle hooks are disabled unless `-AllowInstallScripts` explicitly
allows them; some native modules need this. Validation scripts still execute
reviewed project code, including npm's pre/post script hooks.

Declared pnpm/yarn managers or their lockfiles are rejected rather than silently
switching managers or generating competing locks. Use those standard managers
directly. `npm ci` failures and failed required scripts stop later steps. Successful
steps return objects and put logs on `-Verbose`; `CI=true` is set temporarily.
Projects must define finite noninteractive test scripts; the helper does not guess
runner-specific watch flags.
