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

    It 'rejects trailing line terminators instead of returning invalid SemVer' {
        foreach ($suffix in @("`n", "`r`n", "`r")) {
            { Get-BuildVersion ("refs/tags/v1.2.3" + $suffix) } | Should -Throw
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

    It 'preserves timestamp strings and offsets through JSONL and CSV conversion' {
        $file = Join-Path $TestDrive 'timestamps.jsonl'
        $timestamp = '2024-01-01T10:00:00+05:00'
        Set-Content -LiteralPath $file -Value ('{"stamp":"' + $timestamp + '","nested":{"utc":"2024-01-01T00:00:00.1234000Z"}}')
        $record = Read-JsonLines $file
        $record.stamp | Should -BeOfType string
        $record.stamp | Should -BeExactly $timestamp
        $record.nested.utc | Should -BeExactly '2024-01-01T00:00:00.1234000Z'
        $roundtrip = Join-Path $TestDrive 'timestamps-out.jsonl'
        $record | Write-JsonLines -Path $roundtrip
        (Read-JsonLines $roundtrip).stamp | Should -BeExactly $timestamp
        $row = Convert-JSONL2CSV $file | ConvertFrom-Csv
        $row.stamp | Should -BeExactly $timestamp
        $row.nested | Should -Be '{"utc":"2024-01-01T00:00:00.1234000Z"}'
    }

    It 'retains empty, singleton, nested and null array values' {
        $file = Join-Path $TestDrive 'arrays.jsonl'
        Set-Content -LiteralPath $file -Value '{"empty":[],"one":[1],"nested":[[],[1]],"nulls":[null],"flag":false}'
        $record = Read-JsonLines $file
        ,$record.empty | Should -BeOfType array
        $record.empty.Count | Should -Be 0
        ,$record.one | Should -BeOfType array
        $record.one.Count | Should -Be 1
        $record.nested[0].Count | Should -Be 0
        $record.nested[1].Count | Should -Be 1
        $record.nulls.Count | Should -Be 1
        $record.flag | Should -BeFalse
        $row = Convert-JSONL2CSV $file | ConvertFrom-Csv
        $row.empty | Should -Be '[]'
        $row.one | Should -Be '[1]'
        $row.nested | Should -Be '[[],[1]]'
        $row.nulls | Should -Be '[null]'
    }
}

Describe 'Architecture inspection' {
    It 'reads ARM64, ARM64EC, ARM64X and x64 PE machine headers' {
        foreach ($fixture in @(@{ Machine = 0xaa64; Expected = 'arm64' }, @{ Machine = 0xa641; Expected = 'arm64ec' }, @{ Machine = 0xa64e; Expected = 'arm64x' }, @{ Machine = 0x8664; Expected = 'x64' })) {
            $file = Join-Path $TestDrive "$($fixture.Expected).exe"
            $bytes = [byte[]]::new(152)
            $bytes[0] = 0x4d; $bytes[1] = 0x5a; $bytes[0x3c] = 128
            $bytes[128] = 0x50; $bytes[129] = 0x45
            $bytes[132] = $fixture.Machine -band 0xff; $bytes[133] = $fixture.Machine -shr 8
            [IO.File]::WriteAllBytes($file, $bytes)
            (Get-BinaryArchitecture $file).Architecture | Should -Be $fixture.Expected
        }
    }

    It 'reads complete ELF32/ELF64 headers in either byte order' {
        foreach ($fixture in @(
            @{ Class = 1; Order = 1; Machine = 40; Architecture = 'arm'; Length = 52 },
            @{ Class = 1; Order = 2; Machine = 40; Architecture = 'arm'; Length = 52 },
            @{ Class = 2; Order = 1; Machine = 183; Architecture = 'arm64'; Length = 64 },
            @{ Class = 2; Order = 2; Machine = 183; Architecture = 'arm64'; Length = 64 }
        )) {
            $bytes = [byte[]]::new($fixture.Length)
            $bytes[0] = 0x7f; $bytes[1] = 0x45; $bytes[2] = 0x4c; $bytes[3] = 0x46
            $bytes[4] = $fixture.Class; $bytes[5] = $fixture.Order; $bytes[6] = 1
            $bytes[$(if ($fixture.Order -eq 1) { 18 } else { 19 })] = $fixture.Machine
            $sizeOffset = if ($fixture.Class -eq 1) { 40 } else { 52 }
            if ($fixture.Order -eq 2) { $sizeOffset++ }
            $bytes[$sizeOffset] = $fixture.Length
            $file = Join-Path $TestDrive "$($fixture.Class)-$($fixture.Order).elf"
            [IO.File]::WriteAllBytes($file, $bytes)
            (Get-BinaryArchitecture $file).Architecture | Should -Be $fixture.Architecture
        }
    }

    It 'rejects truncated headers instead of reporting an architecture' {
        $file = Join-Path $TestDrive 'invalid.exe'
        Set-Content -LiteralPath $file -Value 'not a binary'
        { Get-BinaryArchitecture $file } | Should -Throw
        $pe = [byte[]]::new(134)
        $pe[0] = 0x4d; $pe[1] = 0x5a; $pe[0x3c] = 128
        $pe[128] = 0x50; $pe[129] = 0x45; $pe[132] = 0x64; $pe[133] = 0xaa
        [IO.File]::WriteAllBytes($file, $pe)
        { Get-BinaryArchitecture $file } | Should -Throw '*truncated COFF*'
        foreach ($fixture in @(@{ Class = 1; Length = 51 }, @{ Class = 2; Length = 20 }, @{ Class = 2; Length = 63 }, @{ Class = 0; Length = 64 })) {
            $elf = [byte[]]::new($fixture.Length)
            $elf[0] = 0x7f; $elf[1] = 0x45; $elf[2] = 0x4c; $elf[3] = 0x46
            $elf[4] = $fixture.Class; $elf[5] = 1; $elf[18] = 183
            [IO.File]::WriteAllBytes($file, $elf)
            { Get-BinaryArchitecture $file } | Should -Throw '*ELF*'
        }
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
                $reference.GetAttribute('Version') | Should -Be '[1.2.3" test="value]'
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

    It 'pins literal package versions and preserves explicit range or floating intent' {
        InModuleScope UsefulScripts -Parameters @{ FixturePackage = $nupkg } {
            param($FixturePackage)
            Mock Invoke-UsefulNative {
                $project = [xml](Get-Content -LiteralPath $ArgumentList[1] -Raw)
                $project.SelectSingleNode('/Project/ItemGroup/PackageReference').GetAttribute('Version') | Should -Be $expected
                $packageIndex = [array]::IndexOf($ArgumentList, '--packages')
                $folder = Join-Path $ArgumentList[$packageIndex + 1] 'demo.package\1.2.3'
                $null = New-Item -ItemType Directory -Path $folder
                Copy-Item -LiteralPath $FixturePackage -Destination (Join-Path $folder 'demo.nupkg')
            }
            foreach ($case in @(
                @{ Input = '1.2.3'; Expected = '[1.2.3]' },
                @{ Input = '1.2.3-beta.1+build.2'; Expected = '[1.2.3-beta.1+build.2]' },
                @{ Input = '[1.2.3,2.0)'; Expected = '[1.2.3,2.0)' },
                @{ Input = '(,2.0]'; Expected = '(,2.0]' },
                @{ Input = '1.*'; Expected = '1.*' }
            )) {
                $expected = $case.Expected
                $null = Inspect-NuGetPackage -PackageName Demo.Package -Version $case.Input
            }
        }
    }

    It 'rejects MSBuild expansion characters before restoring or creating a project' {
        InModuleScope UsefulScripts {
            Mock Invoke-UsefulNative { throw 'Restore must not run.' }
            foreach ($version in @('$(FixtureProperty)', '@(FixtureItems)', '%(FixtureMetadata)')) {
                { Inspect-NuGetPackage -PackageName Demo.Package -Version $version } | Should -Throw '*MSBuild expansion*'
            }
            Should -Invoke Invoke-UsefulNative -Times 0
        }
    }

    It 'uses an explicitly approved authenticated config while restricting restore sources' {
        InModuleScope UsefulScripts -Parameters @{ FixturePackage = $nupkg } {
            param($FixturePackage)
            $config = Join-Path $TestDrive 'authenticated.config'
            Set-Content -LiteralPath $config -Value '<configuration><packageSources><add key="Private" value="https://feed.example.invalid/v3/index.json" /><add key="Other" value="https://other.example.invalid/v3/index.json" /></packageSources></configuration>'
            Mock Invoke-UsefulNative {
                $configIndex = [array]::IndexOf($ArgumentList, '--configfile')
                $ArgumentList[$configIndex + 1] | Should -Be $config
                @($ArgumentList | Where-Object { $_ -eq '--source' }).Count | Should -Be 1
                $ArgumentList | Should -Contain 'https://feed.example.invalid/v3/index.json'
                $ArgumentList | Should -Not -Contain 'https://other.example.invalid/v3/index.json'
                $ArgumentList | Should -Not -Contain 'https://api.nuget.org/v3/index.json'
                $packageIndex = [array]::IndexOf($ArgumentList, '--packages')
                $folder = Join-Path $ArgumentList[$packageIndex + 1] 'demo.package\1.2.3'
                $null = New-Item -ItemType Directory -Path $folder
                Copy-Item -LiteralPath $FixturePackage -Destination (Join-Path $folder 'demo.nupkg')
            }
            $null = Inspect-NuGetPackage -PackageName Demo.Package -Source https://feed.example.invalid/v3/index.json -NuGetConfig $config
            Test-Path -LiteralPath $config | Should -BeTrue
            Should -Invoke Invoke-UsefulNative -Times 1
        }
    }
}
