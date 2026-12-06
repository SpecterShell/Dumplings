# SPDX-License-Identifier: MIT
param ([Collections.IDictionary]$Context)

$Context.Items['WorkerProfileStarted'] = [Diagnostics.Stopwatch]::GetTimestamp()
$Global:DumplingsSessionStorage['ProfileOrdinal']++
$Global:WorkerProfileFixture = Get-Content -LiteralPath (Join-Path $Context.Task.Path 'Fixture.json') -Raw | ConvertFrom-Json
$Global:WorkerProfileIo = [Collections.Generic.List[string]]::new()
if ($Global:WorkerProfileFixture.LocalFile) { $Context.Task.InstallerFiles[$Global:WorkerProfileFixture.Url] = $Global:WorkerProfileFixture.LocalFile }
if (!$Context.IsParallel) {
  $Context.Items['WorkerProfileParseBefore'] = $Context.Storage['__DumplingsPerformance'].Snapshot() | Where-Object Stage -CEQ 'Parsing'
}
