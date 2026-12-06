#Requires -Version 7.4
<#
.SYNOPSIS
  Apply staged lifecycle rewrites that passed Compare-Batch, without overwriting concurrent task edits.
.PARAMETER InputDirectory
  One batch directory produced by Prepare-Batches. The comparison is rerun against the bytes about to be applied.
#>
param([Parameter(Mandatory)][string]$InputDirectory)
$ErrorActionPreference = 'Stop'
$batch = (Resolve-Path -LiteralPath $InputDirectory).Path
$tasks = (Resolve-Path "$PSScriptRoot/../../../Tasks").Path
$null = & "$PSScriptRoot/Compare-Batch.ps1" -InputDirectory $batch
$results = Get-Content -LiteralPath (Join-Path $batch results.json) -Raw | ConvertFrom-Json -AsHashtable
$history = Get-Content -LiteralPath (Join-Path $batch historical-results.json) -Raw | ConvertFrom-Json -AsHashtable
$manifest = @(Import-Csv -LiteralPath (Join-Path ([IO.Path]::GetDirectoryName($batch)) inventory.csv) | Where-Object Batch -CEQ ([IO.Path]::GetFileName($batch)))
if (-not $manifest.Count -or $manifest.Count -ne $results.Count -or $history.Complete -ne $true -or $history.Results.Count -ne $manifest.Count) { throw 'Incomplete comparison: expected both results for every staged script.' }
$ready = foreach ($row in $manifest) {
  $key = $row.File
  if ($key -notmatch '^[^<>:"/\\|?*]+/[^<>:"/\\|?*]+\.ps1$' -or $key.Split('/')[0] -in '.', '..') { throw "Invalid task path: $key" }
  if (-not $results.Contains($key) -or $results[$key] -isnot [bool]) { throw "Missing or invalid comparison result: $key" }
  $projection = $history.Results[$key]
  if (-not $projection) { throw "Missing historical comparison: $key" }
  if (-not $results[$key] -or $projection.Status -cne 'pass') { Write-Warning "Kept original: $key ($($projection.Reason))"; continue }
  $live = Join-Path $tasks $key
  $before = [IO.Path]::Combine($batch, 'before', $key)
  $after = [IO.Path]::Combine($batch, 'after', $key)
  if ((Get-FileHash -LiteralPath $live).Hash -cne $projection.BeforeScriptSha256 -or
    (Get-FileHash -LiteralPath $before).Hash -cne $projection.BeforeScriptSha256 -or
    (Get-FileHash -LiteralPath $after).Hash -cne $projection.AfterScriptSha256) { throw "Task changed since comparison: $key" }
  [pscustomobject]@{ Source = $after; Destination = $live }
}
foreach ($item in $ready) { [IO.File]::Copy($item.Source, $item.Destination, $true) }
"Applied $(@($ready).Count) of $($manifest.Count) verified scripts in $([IO.Path]::GetFileName($batch))."
