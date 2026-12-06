#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
Summarize fresh-process replay measurements by median. Timings are descriptive.
.PARAMETER Path
One or more measurements.csv files. Each file belongs to one trace and run configuration.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string[]]$Path)

function Get-Median ([double[]]$Values) {
  [Array]::Sort($Values)
  $middle = $Values.Length -shr 1
  if ($Values.Length % 2) { return $Values[$middle] }
  ($Values[$middle - 1] + $Values[$middle]) / 2
}

foreach ($file in Get-Item -Path $Path) {
  foreach ($group in (Import-Csv -LiteralPath $file.FullName | Group-Object Engine, Design)) {
    $rows = $group.Group
    $sample = $rows[0]
    [pscustomobject]@{
      Case = $file.Directory.Name; Engine = $sample.Engine; Design = $sample.Design
      Children = $sample.ConcurrentChildren; Rounds = ($rows.Round | Sort-Object -Unique).Count; RunsPerChild = $sample.Runs; EventsPerRun = $sample.EventsPerRun
      KernelUsPerReplay      = [Math]::Round((Get-Median $rows.KernelMs) * 1000 / [double]$sample.Runs, 2)
      BatchToReportMs        = [Math]::Round((Get-Median $rows.BatchToReportMs), 2)
      ProcessCpuMs           = [Math]::Round((Get-Median $rows.CpuMs), 2)
      PeakPrivateMiB         = [Math]::Round((Get-Median $rows.PeakPrivateCommitBytes) / 1MB, 2)
      PeakWorkingMiB         = [Math]::Round((Get-Median $rows.PeakWorkingSetBytes) / 1MB, 2)
      SampledBatchPrivateMiB = if ([int]$sample.ConcurrentChildren -gt 1) { [Math]::Round((Get-Median $rows.SampledBatchPrivatePeakBytes) / 1MB, 2) }
    }
  }
}
