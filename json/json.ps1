function ConvertFrom-UsefulJsonElement {
    param([System.Text.Json.JsonElement]$Element)
    switch ($Element.ValueKind) {
        Object {
            $properties = [ordered]@{}
            foreach ($property in $Element.EnumerateObject()) {
                if ($properties.Contains($property.Name)) { throw "Duplicate or case-conflicting JSON property '$($property.Name)'." }
                $properties[$property.Name] = ConvertFrom-UsefulJsonElement $property.Value
            }
            [pscustomobject]$properties
        }
        Array {
            $items = @(foreach ($item in $Element.EnumerateArray()) { ConvertFrom-UsefulJsonElement $item })
            ,$items
        }
        String { $Element.GetString() }
        Number { ConvertFrom-Json -InputObject $Element.GetRawText() -ErrorAction Stop }
        True { $true }
        False { $false }
        Null { $null }
        default { throw "Unsupported JSON value kind '$($Element.ValueKind)'." }
    }
}

function Read-JsonLines {
    <#
    .SYNOPSIS
    Streams JSON objects from JSONL files, reporting malformed lines with file and line numbers.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)][Alias('FullName')][string]$Path,
        [switch]$SkipInvalid
    )
    process {
        $file = (Get-Item -LiteralPath $Path -ErrorAction Stop).FullName
        $reader = [IO.File]::OpenText($file)
        try {
            $lineNumber = 0
            while ($null -ne ($line = $reader.ReadLine())) {
                $lineNumber++
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                try {
                    # System.Text.Json preserves timestamp strings on PowerShell 7.4,
                    # where ConvertFrom-Json has no DateKind option.
                    $document = [System.Text.Json.JsonDocument]::Parse($line, [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = 100 })
                    try {
                        if ($document.RootElement.ValueKind -ne 'Object') { throw 'Each nonblank line must contain one JSON object.' }
                        $value = ConvertFrom-UsefulJsonElement $document.RootElement
                    }
                    finally { $document.Dispose() }
                }
                catch {
                    $message = "Invalid JSON object in '$file' at line ${lineNumber}: $($_.Exception.Message)"
                    if (-not $SkipInvalid) { throw $message }
                    Write-Warning $message
                    continue
                }
                $value
            }
        }
        finally { $reader.Dispose() }
    }
}

function Write-JsonLines {
    <#
    .SYNOPSIS
    Writes pipeline objects as UTF-8 JSONL without clobbering an existing file.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, ValueFromPipeline)][ValidateNotNull()][object]$InputObject,
        [Parameter(Mandatory)][string]$Path,
        [ValidateRange(1, 100)][int]$Depth = 20
    )
    begin {
        $file = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        $writer = $null
        $approved = $PSCmdlet.ShouldProcess($file, 'Create JSONL file')
        if ($approved) {
            $stream = [IO.FileStream]::new($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
            $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
        }
    }
    process {
        if ($approved) {
            try {
                if ($InputObject.GetType() -ne [System.Management.Automation.PSCustomObject] -and $InputObject -isnot [Collections.IDictionary]) {
                    throw 'JSONL input must be an object or dictionary, not a scalar or array.'
                }
                $writer.WriteLine((ConvertTo-Json -InputObject $InputObject -Depth $Depth -Compress -WarningAction Stop -ErrorAction Stop))
            }
            catch {
                $writer.Dispose()
                throw
            }
        }
    }
    clean { if ($writer) { $writer.Dispose() } }
}

function Convert-JSONL2CSV {
    <#
    .SYNOPSIS
    Converts JSONL using a two-pass union schema with bounded row memory and JSON-encoded nested values.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)][string]$Path,
        [Parameter(Position = 1)][string]$OutputPath,
        [switch]$SkipInvalid
    )
    process {
        $inputPath = (Get-Item -LiteralPath $Path -ErrorAction Stop).FullName
        $columns = [Collections.Generic.List[string]]::new()
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        Read-JsonLines -Path $inputPath -SkipInvalid:$SkipInvalid | ForEach-Object {
            foreach ($property in $_.PSObject.Properties) {
                if ($seen.Add($property.Name)) { $columns.Add($property.Name) }
            }
        }
        if ($columns.Count -eq 0) { throw "No nonempty JSON objects found in '$Path'." }
        if ($OutputPath) {
            $outputFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
            if (Test-Path -LiteralPath $outputFile) { throw "Output '$outputFile' already exists." }
            if (-not $PSCmdlet.ShouldProcess($outputFile, 'Create CSV file')) { return }
        }
        $rows = {
            Read-JsonLines -Path $inputPath -SkipInvalid:$SkipInvalid | ForEach-Object {
                $row = [ordered]@{}
                foreach ($name in $columns) {
                    $property = $_.PSObject.Properties[$name]
                    if ($property) { $value = $property.Value } else { $value = $null }
                    $row[$name] = if ($null -ne $value -and $value -isnot [string] -and
                        ($value -is [Collections.IEnumerable] -or $value.GetType() -eq [System.Management.Automation.PSCustomObject])) {
                        ConvertTo-Json -InputObject $value -Compress -Depth 100
                    } else { $value }
                }
                [pscustomobject]$row
            }
        }
        if ($OutputPath) {
            & $rows | Export-Csv -LiteralPath $outputFile -Encoding utf8 -NoClobber -ErrorAction Stop
            Get-Item -LiteralPath $outputFile
        } else {
            & $rows | ConvertTo-Csv
        }
    }
}
