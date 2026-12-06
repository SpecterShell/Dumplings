#Requires -Version 7.4
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
Reports elapsed seconds for each batch layout, summing the separate fresh processes within each round.
.PARAMETER Run
Evidence directory containing measurements.json from Measure.ps1.
#>
[CmdletBinding()]
param ([Parameter(Mandatory)][string]$Run)

$rows = Get-Content -LiteralPath (Join-Path $Run 'measurements.json') -Raw | ConvertFrom-Json
$batches = [ordered]@{}
foreach ($row in $rows) {
  $layout = $row.Scenario -replace '-round\d+$' -replace '^fresh-.+$', 'fresh'
  $round = if ($row.Scenario -match '-round(\d+)$') { [int]$Matches[1] } else { 1 }
  $key = "$round/$layout"
  if (!$batches.Contains($key)) {
    $batches[$key] = [ordered]@{ Round = $round; Layout = $layout; Wall = 0.0; Startup = 0.0; Imports = 0.0; Parsing = 0.0 }
  }
  $batch = $batches[$key]
  $batch.Wall += $row.WallMs / 1000
  foreach ($stage in $row.Core.Stages) {
    if ($stage.Stage -cin 'Startup', 'Imports', 'Parsing') { $batch[$stage.Stage] += $stage.Milliseconds / 1000 }
  }
}
foreach ($batch in $batches.Values) { [pscustomobject]$batch }
