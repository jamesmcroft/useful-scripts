function Get-DeveloperEnvironment {
    <#
    .SYNOPSIS
    Reports OS/process architecture, emulation and tool paths without executing detected tools.
    #>
    [CmdletBinding()]
    param()
    $osArchitecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    $processArchitecture = [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString()
    [pscustomobject]@{
        OS = [Runtime.InteropServices.RuntimeInformation]::OSDescription
        OSArchitecture = $osArchitecture
        ProcessArchitecture = $processArchitecture
        IsEmulated = $osArchitecture -ne $processArchitecture
        PowerShellVersion = $PSVersionTable.PSVersion.ToString()
        DotNetRuntime = [Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
        Tools = @(Test-UsefulScriptDependency)
    }
}

function Get-BinaryArchitecture {
    <#
    .SYNOPSIS
    Reads PE/ELF machine IDs without loading or executing a binary; does not inspect hybrid metadata.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)][Alias('FullName')][string]$Path)
    process {
        $file = (Get-Item -LiteralPath $Path -ErrorAction Stop).FullName
        $stream = [IO.File]::OpenRead($file)
        $reader = [IO.BinaryReader]::new($stream)
        try {
            if ($stream.Length -lt 20) { throw "'$Path' is too small to contain a PE/ELF header." }
            $magic = $reader.ReadBytes(4)
            if ($magic[0] -eq 0x4d -and $magic[1] -eq 0x5a) {
                if ($stream.Length -lt 64) { throw "Truncated DOS header in '$Path'." }
                $stream.Position = 0x3c
                $offset = $reader.ReadUInt32()
                if ($offset -lt 64 -or [long]$offset + 24 -gt $stream.Length) { throw "Invalid PE offset or truncated COFF header in '$Path'." }
                $stream.Position = $offset
                if ($reader.ReadUInt32() -ne 0x00004550) { throw "Invalid PE signature in '$Path'." }
                $machine = [int]$reader.ReadUInt16()
                $architectures = @{ 0x014c = 'x86'; 0x8664 = 'x64'; 0xaa64 = 'arm64'; 0xa641 = 'arm64ec'; 0xa64e = 'arm64x'; 0x01c4 = 'arm' }
                $format = 'PE'
            } elseif ($magic[0] -eq 0x7f -and $magic[1] -eq 0x45 -and $magic[2] -eq 0x4c -and $magic[3] -eq 0x46) {
                $elfClass = $reader.ReadByte()
                if ($elfClass -notin @(1, 2)) { throw "Invalid ELF class in '$Path'." }
                $headerLength = if ($elfClass -eq 1) { 52 } else { 64 }
                if ($stream.Length -lt $headerLength) { throw "Truncated ELF header in '$Path'." }
                $byteOrder = $reader.ReadByte()
                if ($byteOrder -notin @(1, 2)) { throw "Invalid ELF byte order in '$Path'." }
                $stream.Position = 18
                $bytes = $reader.ReadBytes(2)
                $machine = if ($byteOrder -eq 1) { [int]$bytes[0] + ([int]$bytes[1] -shl 8) } else { ([int]$bytes[0] -shl 8) + [int]$bytes[1] }
                $architectures = @{ 3 = 'x86'; 62 = 'x64'; 183 = 'arm64'; 40 = 'arm'; 243 = 'riscv' }
                $format = 'ELF'
            } else { throw "'$Path' is not a supported PE or ELF binary." }
            [pscustomobject]@{
                Path = $file
                Format = $format
                Machine = '0x{0:x4}' -f $machine
                Architecture = if ($architectures.ContainsKey($machine)) { $architectures[$machine] } else { 'Unknown' }
            }
        }
        finally { $reader.Dispose() }
    }
}
