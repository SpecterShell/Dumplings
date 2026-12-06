#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Rank staged plugin imports by median elapsed time per worker.
.PARAMETER Run
  A completed Measure.ps1 evidence directory with per-worker plugin timings.
.PARAMETER Layout
  Separate independent fresh processes, reused serial workers and parallel runspaces.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$Run,
  [ValidateSet('Fresh', 'Serial', 'Parallel')][string]$Layout = 'Fresh'
)

$pattern = @{ Fresh = 'fresh-*'; Serial = 'reuse-serial*'; Parallel = 'within-run-two-workers*' }[$Layout]
$records = Get-Content -LiteralPath (Join-Path $Run 'measurements.json') -Raw | ConvertFrom-Json
$samples = foreach ($record in $records.Where({ $_.Scenario -like $pattern })) {
  foreach ($worker in $record.Imports) {
    if (!$worker.Plugins.Count) { throw "Missing plugin timings in $($record.Scenario)." }
    $worker.Plugins
    # Layout validation and loop overhead are timed too, but owned by no individual plugin.
    $other = $worker.PluginImportMs - ($worker.Plugins.Milliseconds | Measure-Object -Sum).Sum
    [pscustomobject]@{ Plugin = '[loader]'; Milliseconds = $other }
  }
}
if (!$samples) { throw "No $Layout worker observations in $Run." }
$rank = foreach ($group in $samples | Group-Object Plugin) {
  $ms = @($group.Group.Milliseconds | Sort-Object)
  $median = ($ms[[int][Math]::Floor(($ms.Count - 1) / 2)] + $ms[[int][Math]::Floor($ms.Count / 2)]) / 2
  [pscustomobject]@{ Plugin = $group.Name; Workers = $ms.Count; MedianMs = [Math]::Round($median, 2); MinMs = [Math]::Round($ms[0], 2); MaxMs = [Math]::Round($ms[-1], 2) }
}
$rank | Sort-Object MedianMs -Descending
