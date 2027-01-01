# Containers

```powershell
Get-ContainerContext
Reset-Docker -WhatIf
Invoke-ContainerBuild -Path . -Tag demo:dev -Platform linux/arm64 -WhatIf
Invoke-ContainerBuild -Path . -Tag registry.example.invalid/team/demo:1.0 `
    -Platform linux/amd64,linux/arm64 -Push -WhatIf
```

Requires Docker CLI and a reachable daemon. Buildx is required for builds; `Reset-Docker` requires a Docker Desktop version supporting `docker desktop restart` (Desktop CLI introduced in 4.37; restart support depends on installed version). Missing features or daemon errors terminate with native diagnostics.

Restart no longer kills matching processes, shuts down all WSL distributions, updates WSL or deletes Docker disks/caches. It confirms interruption of running containers, restarts Desktop via the supported CLI, and then queries the daemon. It is **not a factory reset**; use Docker Desktop's supported Troubleshoot UI for an intentional factory reset after backing up data.

Build defaults to a single `linux/arm64` platform and loads into the local daemon. Select `linux/amd64` for x64. Multiple platforms require explicit `-Push`; they are never silently published or discarded in a build cache. Set up a suitable Buildx builder and any cross-architecture emulation yourself. Windows container targets require compatible hosts/builders; this helper does not install QEMU, change Docker context, create privileged builders or claim cross-compilation is emulation. Dockerfiles execute build code and may access secrets/network: review the context and `.dockerignore` before sending it to a local or remote builder.
