#Requires -Version 7.4
<#
.SYNOPSIS
  Merge 34-family performance sweep results and oracle correctness audits into ranked leaderboard JSON/CSV.
.DESCRIPTION
  Reads perf/results.json and optional oracle/oracle-audit.json from a baseline or post-optimization run
  directory and writes leaderboard.json and leaderboard.csv. When CompareBaselineDirectory is provided,
  also writes paired-diff.json and paired-diff.csv comparing before/after CPU/RAM and manifest hashes.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$RunDirectory,
  [string]$CompareBaselineDirectory
)

$ErrorActionPreference = 'Stop'

function Get-Median {
  param ([double[]]$Values)
  if (!$Values -or !$Values.Count) { return $null }
  $Sorted = @($Values | Sort-Object)
  $Low = [math]::Floor(($Sorted.Count - 1) / 2)
  $High = [math]::Ceiling(($Sorted.Count - 1) / 2)
  return ($Sorted[$Low] + $Sorted[$High]) / 2.0
}

function ConvertTo-MiB {
  param ($Bytes)
  if ($null -eq $Bytes) { return $null }
  return [math]::Round(([double]$Bytes) / 1MB, 2)
}

function Build-RunRows {
  param ([string]$Dir)

  $PerfPath = Join-Path $Dir 'perf/results.json'
  if (!(Test-Path -LiteralPath $PerfPath -PathType Leaf)) { throw "Missing perf results: $PerfPath" }
  $PerfItems = @(Get-Content -LiteralPath $PerfPath -Raw | ConvertFrom-Json)

  $OracleByFamily = @{}
  $OraclePath = Join-Path $Dir 'oracle/oracle-audit.json'
  if (Test-Path -LiteralPath $OraclePath -PathType Leaf) {
    foreach ($O in @(Get-Content -LiteralPath $OraclePath -Raw | ConvertFrom-Json)) {
      $OracleByFamily[$O.Family] = $O
    }
  }

  $Rows = [Collections.Generic.List[object]]::new()
  foreach ($P in $PerfItems) {
    $Samples = @($P.Samples)
    $Cold = if ($Samples.Count -gt 0) { $Samples[0] } else { $null }
    $Warm = @($Samples | Where-Object { $_ -and !$_.Warmup })
    $Oracle = $OracleByFamily[$P.Family]

    $Defects = [Collections.Generic.List[string]]::new()
    if ($P.Status -cne 'Measured') { $Defects.Add("PerfStatus=$($P.Status)($($P.Phase))") }
    if ($P.ScratchFiles -gt 0) { $Defects.Add("PerfScratchLeak=$($P.ScratchFiles)") }
    if ($Oracle) {
      if (!$Oracle.InspectSucceeded) { $Defects.Add('InspectFailed') }
      if (!$Oracle.InspectJsonSerializable) { $Defects.Add('InspectJsonNonSerializable') }
      if ($Oracle.InspectScratchLeaks -gt 0) { $Defects.Add("InspectScratchLeak=$($Oracle.InspectScratchLeaks)") }
      if ($Oracle.ExpandStatus -ceq 'Failed') { $Defects.Add('ExpandFailed') }
      if ($Oracle.ExpandScratchLeaks -gt 0) { $Defects.Add("ExpandScratchLeak=$($Oracle.ExpandScratchLeaks)") }
      if ($Oracle.OracleNotes -and $Oracle.OracleNotes.Count -gt 0) {
        foreach ($N in $Oracle.OracleNotes) {
          if ($N -match 'mismatch') { $Defects.Add($N) }
        }
      }
    }

    $WarmWallMs = Get-Median @($Warm | ForEach-Object { [double]$_.Milliseconds })
    $WarmCpuMs = Get-Median @($Warm | ForEach-Object { [double]$_.CpuMilliseconds })
    $WarmAllocBytes = Get-Median @($Warm | ForEach-Object { [double]$_.AllocatedBytes })

    $Rows.Add([pscustomobject][ordered]@{
        Family               = $P.Family
        Plugin               = $P.Route.Plugin
        PerfStatus           = $P.Status
        FixtureMiB           = ConvertTo-MiB $P.Fixture.Bytes
        ImportMs             = if ($null -ne $P.ImportMilliseconds) { [math]::Round([double]$P.ImportMilliseconds, 1) } else { $null }
        ImportAllocMiB       = ConvertTo-MiB $P.ImportAllocatedBytes
        ColdWallMs           = if ($Cold) { [math]::Round([double]$Cold.Milliseconds, 1) } else { $null }
        ColdCpuMs            = if ($Cold) { [math]::Round([double]$Cold.CpuMilliseconds, 1) } else { $null }
        ColdAllocMiB         = if ($Cold) { ConvertTo-MiB $Cold.AllocatedBytes } else { $null }
        WarmWallMs           = if ($null -ne $WarmWallMs) { [math]::Round($WarmWallMs, 1) } else { $null }
        WarmCpuMs            = if ($null -ne $WarmCpuMs) { [math]::Round($WarmCpuMs, 1) } else { $null }
        WarmAllocMiB         = ConvertTo-MiB $WarmAllocBytes
        PostGcManagedMiB     = ConvertTo-MiB $P.PostGc.ManagedBytes
        PeakWorkingSetMiB    = ConvertTo-MiB $P.AfterRelease.LifetimePeakWorkingSetBytes
        PerfScratchLeaks     = [int]$P.ScratchFiles
        InspectJsonOk        = if ($Oracle) { [bool]$Oracle.InspectJsonSerializable } else { $null }
        InspectScratchLeaks  = if ($Oracle) { [int]$Oracle.InspectScratchLeaks } else { $null }
        ExpandStatus         = if ($Oracle) { $Oracle.ExpandStatus } else { $null }
        ExpandMs             = if ($Oracle -and $null -ne $Oracle.ExpandMs) { [math]::Round([double]$Oracle.ExpandMs, 1) } else { $null }
        ExpandFileCount      = if ($Oracle) { [int]$Oracle.ExpandFileCount } else { $null }
        ExpandManifestSha256 = if ($Oracle) { $Oracle.ExpandManifestSha256 } else { $null }
        OracleTool           = if ($Oracle) { $Oracle.OracleTool } else { $null }
        OracleStatus         = if ($Oracle) { $Oracle.OracleStatus } else { $null }
        OracleFileCount      = if ($Oracle) { [int]$Oracle.OracleFileCount } else { $null }
        OracleMatchedSha256  = if ($Oracle) { [int]$Oracle.OracleMatchedSha256 } else { $null }
        Defects              = ($Defects -join '; ')
      })
  }
  return $Rows.ToArray()
}

$ResolvedRun = (Resolve-Path -LiteralPath $RunDirectory).ProviderPath
$Rows = @(Build-RunRows -Dir $ResolvedRun)
$Ranked = @($Rows | Sort-Object -Property @{ Expression = { if ($null -eq $_.WarmAllocMiB) { -1.0 } else { [double]$_.WarmAllocMiB } }; Descending = $true }, @{ Expression = { $_.Family }; Descending = $false })

$Ranked | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $ResolvedRun 'leaderboard.json') -Encoding utf8NoBOM
$Ranked | Export-Csv -LiteralPath (Join-Path $ResolvedRun 'leaderboard.csv') -NoTypeInformation

if ($CompareBaselineDirectory) {
  $ResolvedBase = (Resolve-Path -LiteralPath $CompareBaselineDirectory).ProviderPath
  $BaseRows = @{}
  foreach ($B in @(Build-RunRows -Dir $ResolvedBase)) { $BaseRows[$B.Family] = $B }
  $Diffs = foreach ($A in $Ranked) {
    $B = $BaseRows[$A.Family]
    if (!$B) { continue }
    $AllocDeltaPct = if ($B.WarmAllocMiB -gt 0 -and $null -ne $A.WarmAllocMiB) { [math]::Round((($A.WarmAllocMiB - $B.WarmAllocMiB) / $B.WarmAllocMiB) * 100, 1) } else { $null }
    $WallDeltaPct = if ($B.WarmWallMs -gt 0 -and $null -ne $A.WarmWallMs) { [math]::Round((($A.WarmWallMs - $B.WarmWallMs) / $B.WarmWallMs) * 100, 1) } else { $null }
    $WsDeltaPct = if ($B.PeakWorkingSetMiB -gt 0 -and $null -ne $A.PeakWorkingSetMiB) { [math]::Round((($A.PeakWorkingSetMiB - $B.PeakWorkingSetMiB) / $B.PeakWorkingSetMiB) * 100, 1) } else { $null }
    [pscustomobject][ordered]@{
      Family            = $A.Family
      BaseWarmWallMs    = $B.WarmWallMs
      AfterWarmWallMs   = $A.WarmWallMs
      WarmWallDeltaPct  = $WallDeltaPct
      BaseWarmAllocMiB  = $B.WarmAllocMiB
      AfterWarmAllocMiB = $A.WarmAllocMiB
      WarmAllocDeltaPct = $AllocDeltaPct
      BasePeakWsMiB     = $B.PeakWorkingSetMiB
      AfterPeakWsMiB    = $A.PeakWorkingSetMiB
      PeakWsDeltaPct    = $WsDeltaPct
      BasePostGcMiB     = $B.PostGcManagedMiB
      AfterPostGcMiB    = $A.PostGcManagedMiB
      ExpandHashMatched = ($B.ExpandManifestSha256 -ceq $A.ExpandManifestSha256)
      BaseDefects       = $B.Defects
      AfterDefects      = $A.Defects
    }
  }
  $Diffs | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $ResolvedRun 'paired-diff.json') -Encoding utf8NoBOM
  $Diffs | Export-Csv -LiteralPath (Join-Path $ResolvedRun 'paired-diff.csv') -NoTypeInformation
}

$Ranked | Format-Table Family, WarmWallMs, WarmCpuMs, WarmAllocMiB, PostGcManagedMiB, PeakWorkingSetMiB, ExpandStatus, Defects -AutoSize
