# Windows and ARM64 engineering

```powershell
Get-DeveloperEnvironment | ConvertTo-Json -Depth 5
Get-ChildItem .\bin -File -Filter *.dll | Get-BinaryArchitecture
Get-BinaryArchitecture .\app.exe
Get-BinaryArchitecture .\linux-app
Invoke-DotNetCheck -Restore -Architecture arm64
Invoke-ContainerBuild -Tag demo:arm64 -Platform linux/arm64
```

`Get-DeveloperEnvironment` reports OS and process architectures separately, with `IsEmulated` when they differ, the runtime and optional tool paths. It does not launch the tools, change SDKs, install packages or require elevation. On Windows ARM64, an x64 PowerShell process is distinguishable from a native ARM64 process. Matching architectures do not prove the absence of all virtualization.

`Get-BinaryArchitecture` reads only PE/ELF headers using bounded seeks, without loading/executing the binary. PE recognizes x86, x64, ARM, ARM64 and explicit ARM64EC/ARM64X machine IDs; hybrid metadata is not inspected. Linked hybrid images using an ordinary x64/ARM64 machine ID are reported as `x64`/`arm64`, not as hybrid. ELF reads either byte order and recognizes x86/x64/ARM/ARM64/RISC-V machine IDs. Unknown machine IDs return `Unknown` with their numeric `Machine`; unsupported formats, invalid ELF classes and incomplete ELF/PE COFF headers throw. This is not validation of the entire binary. Mach-O/universal binaries are not currently wrapped; use standard platform inspection tools.

The result describes the **container machine header**, not all code inside it. In particular, managed AnyCPU assemblies may have an x86 PE header while running natively on other architectures. Use .NET tooling to inspect CLR flags. NuGet RID/path hints are available through `Inspect-NuGetPackage`, but neither file names nor headers establish dependency availability or full ARM64 compatibility.

Use the native Windows SDK/MSBuild/WinGet/WSL tools for their standard operations; this module intentionally avoids automatic SDK/registry/PATH changes. Build/run architecture-specific tests on the target hardware as well as cross-compiling.
