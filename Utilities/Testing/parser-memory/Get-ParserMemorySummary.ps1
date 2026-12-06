#Requires -Version 7.4
<#
.SYNOPSIS
  Reduce saved parser-memory JSONL traces without running parsers again.
.PARAMETER RunDirectory
  A measurement directory created by Measure-ParserMemory.ps1.
#>
[CmdletBinding()]
param ([Parameter(Mandatory)][string]$RunDirectory)

$ErrorActionPreference = 'Stop'
$Run = Get-Content -LiteralPath (Join-Path $RunDirectory 'run.json') -Raw | ConvertFrom-Json
$Rows = @(foreach ($Mode in $Run.Modes) {
    foreach ($Policy in $Run.Policies) {
      foreach ($Line in [IO.File]::ReadLines((Join-Path $RunDirectory "$Mode-$Policy.jsonl"))) {
        $Line | ConvertFrom-Json
      }
    }
  })

function Get-Median ([double[]]$Value) {
  if (!$Value.Count) { return $null }
  [array]::Sort($Value)
  $Middle = [int][math]::Floor($Value.Count / 2)
  if ($Value.Count % 2) { return $Value[$Middle] }
  return ($Value[$Middle - 1] + $Value[$Middle]) / 2
}

$Failures = @($Rows | Where-Object Failure)
$Measured = @($Rows | Where-Object { $_.Pass -gt 0 -and -not $_.Failure })
$Routes = @(foreach ($Group in $Measured | Group-Object Mode, Policy) {
    $Series = @($Group.Group | Sort-Object Sequence)
    $Boundary = @($Series | Where-Object Fixture -CEQ $Run.Cases[-1].Id)
    $First = $Boundary[0]
    $Last = $Boundary[-1]
    $Collected = $First.Policy -eq 'FullGc'
    [ordered]@{
      Mode = $First.Mode; Policy = $First.Policy; HostPid = $First.HostPid
      Samples                       = $Series.Count
      FirstPass = $First.Pass; LastPass = $Last.Pass
      PassEndNaturalManagedBytes    = @($Boundary.PostNatural.ManagedBytes)
      PassEndManagedLiveBytes       = if ($Collected) { @($Boundary.PostFullGc.ManagedBytes) }
      PassEndGcCommittedBytes       = if ($Collected) { @($Boundary.PostFullGc.GcCommittedBytes) } else { @($Boundary.PostNatural.GcCommittedBytes) }
      PassEndPrivateBytes           = if ($Collected) { @($Boundary.PostFullGc.PrivateBytes) } else { @($Boundary.PostNatural.PrivateBytes) }
      PassEndWorkingSetBytes        = if ($Collected) { @($Boundary.PostFullGc.WorkingSetBytes) } else { @($Boundary.PostNatural.WorkingSetBytes) }
      PassEndAssemblyCounts         = if ($Collected) { @($Boundary.PostFullGc.AssemblyCount) } else { @($Boundary.PostNatural.AssemblyCount) }
      PassEndHandleCounts           = if ($Collected) { @($Boundary.PostFullGc.HandleCount) } else { @($Boundary.PostNatural.HandleCount) }
      RootAliveAfterFullGc          = if ($Collected) { @($Series | Where-Object ResultRootAliveAfterFullGc).Count }
      LatestHostPeakWorkingSetBytes = if ($Collected) { $Last.PostFullGc.LifetimePeakWorkingSetBytes } else { $Last.PostNatural.LifetimePeakWorkingSetBytes }
      Cases                         = @(foreach ($Fixture in $Series | Group-Object Fixture) {
          $Items = @($Fixture.Group)
          [ordered]@{
            Id                             = $Fixture.Name
            Samples                        = $Items.Count
            MedianMilliseconds             = Get-Median $Items.Milliseconds
            MedianAllocatedBytes           = Get-Median @(foreach ($Row in $Items) { $Row.PostNatural.AllocatedBytes - $Row.Pre.AllocatedBytes })
            MedianNaturalManagedDeltaBytes = Get-Median @(foreach ($Row in $Items) { $Row.PostNatural.ManagedBytes - $Row.Pre.ManagedBytes })
            FirstPostFullGcLiveBytes       = if ($Collected) { $Items[0].PostFullGc.ManagedBytes }
            LastPostFullGcLiveBytes        = if ($Collected) { $Items[-1].PostFullGc.ManagedBytes }
          }
        })
    }
  })
$IdentityDifferences = @(foreach ($Fixture in $Measured | Group-Object Fixture) {
    $Identities = @($Fixture.Group.Identity | ForEach-Object { $_ | ConvertTo-Json -Compress } | Select-Object -Unique)
    if ($Identities.Count -ne 1) { [ordered]@{ Fixture = $Fixture.Name; Identities = $Identities } }
  })
$Expected = $Run.Cases.Count * ($Run.Passes + $Run.WarmupPasses) * $Run.Modes.Count * $Run.Policies.Count
[ordered]@{
  ExpectedRows = $Expected; TotalRows = $Rows.Count; MeasuredRows = $Measured.Count; Failures = $Failures.Count
  IdentityDifferences = $IdentityDifferences; Routes = $Routes
} | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $RunDirectory 'summary.json')
if ($Failures -or $Expected -ne $Rows.Count -or $IdentityDifferences) {
  throw 'Missing or failed samples, or scalar identity differed across repeated parses. See summary.json.'
}
