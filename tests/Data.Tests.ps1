BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\UsefulScripts\UsefulScripts.psd1') -Force -DisableNameChecking
}

Describe 'Build versions' {
    It 'preserves prerelease and build metadata' {
        Get-BuildVersion 'refs/tags/v1.2.3-rc.1+build.004' | Should -Be '1.2.3-rc.1+build.004'
        Get-BuildVersion '0.0.0+0' | Should -Be '0.0.0+0'
    }
    It 'rejects malformed or ambiguous values instead of inventing a build version' {
        foreach ($value in @('nonsense', 'feature/1.2.3', '1.2', '01.2.3', '1.2.3-01', '1.2.3.4', '1.2.3+')) {
            { Get-BuildVersion $value } | Should -Throw
        }
    }
}

Describe 'Streaming JSON Lines' {
    It 'unions heterogeneous schemas and encodes nested values without losing columns' {
        $inputPath = Join-Path $TestDrive 'data [1].jsonl'
        Set-Content -LiteralPath $inputPath -Value @('{"a":1,"nested":{"x":2}}', '', '{"b":[1,2],"a":3}')
        $csv = @(Convert-JSONL2CSV -Path $inputPath)
        $rows = @($csv | ConvertFrom-Csv)
        $rows.Count | Should -Be 2
        $rows[0].a | Should -Be '1'
        $rows[0].nested | Should -Be '{"x":2}'
        $rows[1].b | Should -Be '[1,2]'
        $rows[0].PSObject.Properties.Name | Should -Contain 'b'
        $output = Join-Path $TestDrive 'data.csv'
        (Convert-JSONL2CSV $inputPath $output).FullName | Should -Be $output
        { Convert-JSONL2CSV $inputPath $output } | Should -Throw '*already exists*'
    }

    It 'reports invalid lines, rejects scalar/array/null records and skips only when requested' {
        $file = Join-Path $TestDrive 'invalid.jsonl'
        foreach ($invalid in @('{bad}', '[]', 'null', '5', '"text"')) {
            Set-Content -LiteralPath $file -Value @('{"ok":true}', $invalid)
            { Read-JsonLines $file } | Should -Throw '*line 2*'
            @(Read-JsonLines $file -SkipInvalid -WarningAction SilentlyContinue).Count | Should -Be 1
        }
    }

    It 'roundtrips pipeline objects and refuses clobbering' {
        $file = Join-Path $TestDrive 'out.jsonl'
        @([pscustomobject]@{ a = 1 }, [pscustomobject]@{ a = 2 }) | Write-JsonLines -Path $file
        @(Read-JsonLines $file).a | Should -Be @(1, 2)
        { [pscustomobject]@{ a = 3 } | Write-JsonLines -Path $file } | Should -Throw
        @(Read-JsonLines $file).Count | Should -Be 2
    }

    It 'does not write during previews' {
        $file = Join-Path $TestDrive 'preview.jsonl'
        [pscustomobject]@{ a = 1 } | Write-JsonLines -Path $file -WhatIf
        Test-Path -LiteralPath $file | Should -BeFalse
    }
}

Describe 'Architecture inspection' {
    It 'reads ARM64, ARM64EC, ARM64X and x64 PE machine headers' {
        foreach ($fixture in @(@{ Machine = 0xaa64; Expected = 'arm64' }, @{ Machine = 0xa641; Expected = 'arm64ec' }, @{ Machine = 0xa64e; Expected = 'arm64x' }, @{ Machine = 0x8664; Expected = 'x64' })) {
            $file = Join-Path $TestDrive "$($fixture.Expected).exe"
            $bytes = [byte[]]::new(134)
            $bytes[0] = 0x4d; $bytes[1] = 0x5a; $bytes[0x3c] = 128
            $bytes[128] = 0x50; $bytes[129] = 0x45
            $bytes[132] = $fixture.Machine -band 0xff; $bytes[133] = $fixture.Machine -shr 8
            [IO.File]::WriteAllBytes($file, $bytes)
            (Get-BinaryArchitecture $file).Architecture | Should -Be $fixture.Expected
        }
    }

    It 'reads little- and big-endian ELF ARM64 headers' {
        foreach ($order in @(1, 2)) {
            $bytes = [byte[]]::new(20)
            $bytes[0] = 0x7f; $bytes[1] = 0x45; $bytes[2] = 0x4c; $bytes[3] = 0x46
            $bytes[4] = 2; $bytes[5] = $order
            $bytes[$(if ($order -eq 1) { 18 } else { 19 })] = 183
            $file = Join-Path $TestDrive "arm64-$order.elf"
            [IO.File]::WriteAllBytes($file, $bytes)
            (Get-BinaryArchitecture $file).Architecture | Should -Be 'arm64'
        }
    }

    It 'rejects truncated headers instead of reporting an architecture' {
        $file = Join-Path $TestDrive 'invalid.exe'
        Set-Content -LiteralPath $file -Value 'not a binary'
        { Get-BinaryArchitecture $file } | Should -Throw
    }
}

Describe 'Local NuGet inspection' {
    BeforeAll {
        $source = Join-Path $TestDrive 'package'
        $null = New-Item -ItemType Directory -Path (Join-Path $source 'runtimes\win-arm64\native')
        Set-Content -LiteralPath (Join-Path $source 'runtimes\win-arm64\native\demo.dll') -Value 'fixture'
        $nupkg = Join-Path $TestDrive 'demo.nupkg'
        [IO.Compression.ZipFile]::CreateFromDirectory($source, $nupkg)
    }

    It 'returns RID and architecture objects without needing dotnet' {
        $entry = Inspect-NuGetPackage -Path $nupkg -Filter 'demo'
        $entry.Architecture | Should -Be 'arm64'
        $entry.RuntimeIdentifier | Should -Be 'win-arm64'
        $entry.Size | Should -BeGreaterThan 0
    }

    It 'extracts to an absolute destination and never overwrites it' {
        $destination = Join-Path $TestDrive 'extracted'
        $null = Inspect-NuGetPackage -Path $nupkg -ExtractTo $destination
        Test-Path -LiteralPath (Join-Path $destination 'runtimes\win-arm64\native\demo.dll') | Should -BeTrue
        { Inspect-NuGetPackage -Path $nupkg -ExtractTo $destination } | Should -Throw '*already exists*'
    }

    It 'rejects traversal entries before writing any package files' {
        $unsafe = Join-Path $TestDrive 'unsafe.nupkg'
        $zip = [IO.Compression.ZipFile]::Open($unsafe, [IO.Compression.ZipArchiveMode]::Create)
        try { $null = $zip.CreateEntry('../escape.txt') } finally { $zip.Dispose() }
        $destination = Join-Path $TestDrive 'unsafe-extract'
        { Inspect-NuGetPackage -Path $unsafe -ExtractTo $destination } | Should -Throw '*Unsafe archive entry*'
        Test-Path -LiteralPath (Join-Path $TestDrive 'escape.txt') | Should -BeFalse
        Test-Path -LiteralPath $destination | Should -BeFalse
    }

    It 'restores once with escaped XML and only the explicitly selected feed' {
        InModuleScope UsefulScripts -Parameters @{ FixturePackage = $nupkg } {
            param($FixturePackage)
            Mock Invoke-UsefulNative {
                $project = [xml](Get-Content -LiteralPath $ArgumentList[1] -Raw)
                $reference = $project.SelectSingleNode('/Project/ItemGroup/PackageReference')
                $reference.GetAttribute('Version') | Should -Be '1.2.3" test="value'
                $configIndex = [array]::IndexOf($ArgumentList, '--configfile')
                (Get-Content -LiteralPath $ArgumentList[$configIndex + 1] -Raw) | Should -Match '<clear\s*/>'
                $packageIndex = [array]::IndexOf($ArgumentList, '--packages')
                $folder = Join-Path $ArgumentList[$packageIndex + 1] 'demo.package\1.2.3'
                $null = New-Item -ItemType Directory -Path $folder
                Copy-Item -LiteralPath $FixturePackage -Destination (Join-Path $folder 'demo.nupkg')
            } -ParameterFilter { $FilePath -eq 'dotnet' }
            $result = @(Inspect-NuGetPackage -PackageName Demo.Package -Version '1.2.3" test="value' -Source https://feed.example.invalid/v3/index.json)
            $result.Count | Should -Be 1
            Should -Invoke Invoke-UsefulNative -Times 1 -ParameterFilter {
                $FilePath -eq 'dotnet' -and 'https://feed.example.invalid/v3/index.json' -in $ArgumentList -and
                'https://api.nuget.org/v3/index.json' -notin $ArgumentList
            }
        }
    }
}
