#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param([Parameter(Mandatory)][string]$RunDirectory)

$ErrorActionPreference = 'Stop'
$Root = (Get-Item -LiteralPath $RunDirectory).FullName
$Run = Get-Content -Raw -LiteralPath (Join-Path $Root 'run.json') | ConvertFrom-Json
$Processes = @(Get-Content -LiteralPath (Join-Path $Root 'samples.jsonl') | ForEach-Object { ConvertFrom-Json -InputObject $_ })
$Expected = 2 * $Run.Fixtures.Count * $Run.Pairs
if ($Processes.Count -ne $Expected) { throw "The experiment has incomplete timing results: $($Processes.Count)/$Expected." }

$Routes = @('inprocess')
$Variants = @('stock', 'prebuilt')
foreach ($Route in $Routes) {
  $Trees = @{}
  foreach ($Variant in $Variants) {
    $Stage = Join-Path $Root "$Route-$Variant"
    $Trees[$Variant] = @(Get-ChildItem -LiteralPath $Stage -Recurse -File | Sort-Object FullName | ForEach-Object {
        [pscustomobject]@{ Path = [IO.Path]::GetRelativePath($Stage, $_.FullName).Replace('\', '/'); Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
      })
    $Trees[$Variant] | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Root "$Route-$Variant-stage-sha256.json")
  }
  foreach ($Variant in $Variants | Where-Object { $_ -ne 'stock' }) {
    $Delta = @(Compare-Object $Trees.stock $Trees[$Variant] -Property Path, Sha256 -CaseSensitive)
    $Name = "$Route-stage-diff.json"
    $Delta | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Root $Name)
    $Pattern = '(?:/Libraries/Infrastructure/Runtime\.psm1$|/Assets/Prebuilt/[^/]+\.dll$)'
    if (@($Delta | Where-Object Path -NotMatch $Pattern).Count) { throw "Unexpected $Route stage differences. Review $Name." }
  }
}

function Median ([double[]]$Values) {
  if (!$Values.Count) { return }
  $Sorted = @($Values | Sort-Object)
  $Middle = [int][Math]::Floor($Sorted.Count / 2)
  if ($Sorted.Count % 2) { return $Sorted[$Middle] }
  ($Sorted[$Middle - 1] + $Sorted[$Middle]) / 2.0
}

$Rows = @(foreach ($Group in $Processes | Group-Object Route, Key, Variant) {
    foreach ($Phase in 'Cold', 'Warm') {
      $Calls = @($Group.Group.Samples | Where-Object Phase -CEQ $Phase)
      if (!$Calls.Count) { continue }
      $Row = [ordered]@{ Route = $Group.Group[0].Route; Key = $Group.Group[0].Key; Variant = $Group.Group[0].Variant; Phase = $Phase; Processes = $Group.Count; Calls = $Calls.Count }
      foreach ($Metric in 'ElapsedMs', 'HostCpuMs', 'HostAllocatedBytes', 'HostPrivatePeakBytes', 'HostWorkingSetPeakBytes', 'HostLifetimeWorkingSetPeakBytes') {
        $Observed = @($Calls | ForEach-Object { $_.$Metric } | Where-Object { $null -ne $_ })
        $Row[$Metric] = Median $Observed
      }
      [pscustomobject]$Row
    }
  })
$Rows | Export-Csv -LiteralPath (Join-Path $Root 'summary.csv') -NoTypeInformation
$Rows | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Root 'summary.json')
$ParityName = '^inprocess-.+(?<!-stock)(?<!-prebuilt)-parity\.json$'
$Parity = @(Get-ChildItem -LiteralPath $Root -File -Filter '*-parity.json' | Where-Object Name -Match $ParityName |
    ForEach-Object { Get-Content -Raw -LiteralPath $_.FullName | ConvertFrom-Json })
$ParityCount = $Run.Fixtures.Count
if ($Parity.Count -ne $ParityCount -or @($Parity | Where-Object { !$_.StructurallyIdentical }).Count) {
  throw 'At least one required full-result parity check is absent or failed.'
}
$Parity | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Root 'parity-summary.json')
