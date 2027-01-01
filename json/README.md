# JSON Lines

```powershell
Read-JsonLines -Path .\events.jsonl | Where-Object level -EQ error
Get-GitRepositoryStatus | Write-JsonLines -Path .\status.jsonl
Convert-JSONL2CSV -Path .\events.jsonl -OutputPath .\events.csv
Convert-JSONL2CSV -Path .\events.jsonl | ConvertFrom-Csv
```

`Read-JsonLines` streams UTF-8 records with one object per nonblank line. Malformed JSON and non-object records fail with a filename/line number. Explicit `-SkipInvalid` warns instead. It never silently drops bad data. Timestamp-shaped values remain strings, preserving offsets and fractional-second text on PowerShell 7.4 as well as newer versions. Empty, singleton and nested arrays retain their shape. Duplicate/case-conflicting object keys are rejected.

`Write-JsonLines` creates a new UTF-8-without-BOM file and disposes resources even when a pipeline stops. Input must be an object/dictionary. Existing files are not overwritten; depth truncation fails rather than silently losing properties. On a serialization or downstream failure, a partially written file may remain; review/delete that exact file before retrying.

`Convert-JSONL2CSV` makes **two streaming passes**: collect a union of column names, then emit rows. Memory grows with the schema and largest record, not row count. The input must remain unchanged across passes. Later rows' extra fields are not discarded; nested objects/arrays use compact JSON rather than lossy comma joining. PowerShell property-name comparisons are case-insensitive.

Output without `-OutputPath` now includes the CSV header. Output files are never overwritten and `-WhatIf` validates input without writing. Blank lines are ignored. This is a data conversion, not spreadsheet sanitization: values beginning with formula characters remain intact. Treat untrusted CSV as data when opening in a spreadsheet; apply your application's formula-injection policy there.
