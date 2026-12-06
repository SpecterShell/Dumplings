#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param([Parameter(Mandatory)][string]$RunDirectory)

$ErrorActionPreference = 'Stop'
$config = Get-Content -LiteralPath (Join-Path $RunDirectory 'configuration.json') -Raw | ConvertFrom-Json
$rows = @(foreach ($case in (Get-ChildItem -LiteralPath $RunDirectory -Directory | Where-Object Name -Match '^(Stock|Shared)-[0-9]+-[0-9]+$')) {
    $row = Get-Content -LiteralPath (Join-Path $case.FullName 'summary.json') -Raw | ConvertFrom-Json
    foreach ($job in $row.Jobs) {
      if ($job.Path -cne $config.FixtureSpec.Member -or $job.Length -ne $config.FixtureSpec.MemberBytes -or
        $job.Sha256 -cne $config.FixtureSpec.MemberSha256) { throw "Payload parity failed: $($case.Name)" }
    }
    if ($row.Jobs.Count -ne $row.Concurrency -or $row.EndTempFiles -ne 0) { throw "Incomplete batch or leftover spool: $($case.Name)" }
    $row
  })
if (!$rows.Count) { throw 'No completed batches found.' }

function Get-Median([double[]]$Values) {
  $sorted = @($Values | Sort-Object)
  $n = $sorted.Count
  $lower = [Math]::Floor(($n - 1) / 2)
  $upper = [Math]::Floor($n / 2)
  ($sorted[$lower] + $sorted[$upper]) / 2
}

$groups = @(foreach ($group in ($rows | Group-Object Concurrency, Mode | Sort-Object Name)) {
    $cases = $group.Group
    $wall = $cases.WallMilliseconds | Measure-Object -Minimum -Maximum
    $private = $cases.PeakPrivateBytes | Measure-Object -Minimum -Maximum
    [pscustomobject][ordered]@{
      Mode = $cases[0].Mode; Concurrency = $cases[0].Concurrency; Runs = $cases.Count
      SecondsMedian             = [Math]::Round((Get-Median $cases.WallMilliseconds) / 1000, 3)
      SecondsMin                = [Math]::Round($wall.Minimum / 1000, 3)
      SecondsMax                = [Math]::Round($wall.Maximum / 1000, 3)
      PeakPrivateMiBMedian      = [Math]::Round((Get-Median $cases.PeakPrivateBytes) / 1MB, 2)
      PeakPrivateMiBMin         = [Math]::Round($private.Minimum / 1MB, 2)
      PeakPrivateMiBMax         = [Math]::Round($private.Maximum / 1MB, 2)
      PeakPrivateDeltaMiBMedian = [Math]::Round((Get-Median $cases.PeakPrivateDeltaBytes) / 1MB, 2)
      PeakTempMiBMedian         = [Math]::Round((Get-Median $cases.PeakTempBytesObserved) / 1MB, 2)
      PeakTempMiBMax            = [Math]::Round(($cases.PeakTempBytesObserved | Measure-Object -Maximum).Maximum / 1MB, 2)
      ExpectedTempWrittenMiB    = [Math]::Round($cases[0].ExpectedSpoolBytesWritten / 1MB, 2)
      Outputs                   = ($cases.Jobs | Measure-Object).Count
    }
  })
[ordered]@{ FixtureSha256 = $config.FixtureSha256; Member = $config.FixtureSpec.Member; MemberSha256 = $config.FixtureSpec.MemberSha256; Results = $groups } |
  ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $RunDirectory 'comparison.json')
$groups
