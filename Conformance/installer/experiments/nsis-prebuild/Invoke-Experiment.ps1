#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param(
  [string]$OutputDirectory,
  [string]$PreparedStages,
  [string]$PerformanceMutex = 'Local\Dumplings-NSIS-Native-Performance',
  [ValidateRange(1, 8)][int]$Pairs = 1,
  [ValidateRange(1, 4)][int]$WarmCalls = 1,
  [ValidateRange(25, 500)][int]$PollMilliseconds = 100,
  [string[]]$Key = @(),
  [switch]$WaitForPeerExperiments
)

$ErrorActionPreference = 'Stop'
$env:DUMPLINGS_TEST_OFFLINE = '1'
$Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
if (!$OutputDirectory) {
  $OutputDirectory = Join-Path $Repo "Sandbox/Evidence/nsis-native-experiments/prebuild/$([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff'))"
}
$Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$Cache = (Get-Item -LiteralPath (Join-Path $Repo '../Dumplings-TestFixtures')).FullName
$Cases = (Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Fixtures.psd1')).Fixtures
if ($Key) {
  foreach ($Name in $Key) { if ($Name -cnotin $Cases.Key) { throw "Unknown fixture: $Name" } }
  $Cases = @($Cases | Where-Object { $_.Key -cin $Key })
}
foreach ($Case in $Cases) {
  $Item = Get-Item -LiteralPath (Join-Path $Cache $Case.Path)
  $Case.FullPath = $Item.FullName; $Case.Bytes = $Item.Length
  if ((Get-FileHash -LiteralPath $Item.FullName).Hash -cne $Case.Sha256) { throw "Fixture hash mismatch: $($Case.Key)" }
}

function Save-Json ($Data, [string]$Name) {
  ConvertTo-Json -InputObject $Data -Depth 20 | Set-Content -LiteralPath (Join-Path $Root $Name)
}

function Wait-ForPeers {
  if (!$WaitForPeerExperiments) { return }
  $Deadline = [Diagnostics.Stopwatch]::StartNew()
  $Reported = $false
  while (Get-CimInstance Win32_Process -Filter "Name = 'pwsh.exe'" | Where-Object {
      $_.ProcessId -ne $PID -and $_.CommandLine -match '[\\/]experiments[\\/]nsis-(?:heap|replay|integration)[\\/]'
    }) {
    if (!$Reported) { Write-Host 'Waiting for heap, replay, or integration benchmark processes to finish.'; $Reported = $true }
    if ($Deadline.Elapsed.TotalMinutes -ge 20) { throw 'Other NSIS experiment processes are still running.' }
    Start-Sleep -Seconds 5
  }
}

function Invoke-Child ($Case, [string]$Variant, [string]$Mode, [string]$Name, [int]$Warm) {
  $Record = Join-Path $Root "$Name.json"
  $Stage = Join-Path $Root "inprocess-$Variant"
  $Start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
  $Start.WorkingDirectory = $Root
  $Start.UseShellExecute = $false; $Start.CreateNoWindow = $true
  $Start.RedirectStandardOutput = $true; $Start.RedirectStandardError = $true
  foreach ($Value in @('-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'Measure-Staged.ps1'), '-Stage', $Stage,
      '-Fixture', $Case.FullPath, '-Key', $Case.Key, '-Mode', $Mode, '-Record', $Record, '-WarmCalls', $Warm)) {
    $Start.ArgumentList.Add([string]$Value)
  }

  $Stopwatch = [Diagnostics.Stopwatch]::StartNew()
  $HostProcess = [Diagnostics.Process]::Start($Start)
  $Samples = [Collections.Generic.List[object]]::new()
  try {
    $StdOut = $HostProcess.StandardOutput.ReadToEndAsync(); $StdErr = $HostProcess.StandardError.ReadToEndAsync()
    while (!$HostProcess.WaitForExit($PollMilliseconds)) {
      if ($Stopwatch.Elapsed.TotalMinutes -gt 10) { throw "Child exceeded its ten-minute watchdog: $Name" }
      if ($Mode -ne 'Timing') { continue }
      $Now = [Diagnostics.Stopwatch]::GetTimestamp()
      try {
        $HostProcess.Refresh()
        $Poll = [ordered]@{ Ticks = $Now; HostPrivateBytes = $HostProcess.PrivateMemorySize64; HostWorkingSetBytes = $HostProcess.WorkingSet64 }
      } catch [InvalidOperationException] {
        if (!$HostProcess.HasExited) { throw }
        break
      }
      $Samples.Add($Poll)
    }
    if ($HostProcess.ExitCode -or ![IO.File]::Exists($Record)) { throw "Child failed ($Name): $($StdErr.Result) $($StdOut.Result)" }
  } finally {
    if (!$HostProcess.HasExited) { $HostProcess.Kill($true); $HostProcess.WaitForExit() }
    $HostProcess.Dispose()
  }
  if ($Mode -eq 'Parity') { return $Record }

  Save-Json ($Samples.ToArray()) "$Name-memory-polls.json"
  $Result = Get-Content -Raw -LiteralPath $Record | ConvertFrom-Json -AsHashtable
  if ($Result.Frequency -ne [Diagnostics.Stopwatch]::Frequency) { throw 'Parent and child clocks are not comparable.' }
  foreach ($Call in $Result.Samples) {
    $Window = @($Samples | Where-Object { $_.Ticks -ge $Call.BeginTicks -and $_.Ticks -le $Call.EndTicks })
    if (!$Window.Count) { throw "No memory samples within $Name $($Call.Phase)." }
    $Call.MemoryPolls = $Window.Count
    $Call.HostPrivatePeakBytes = ($Window.HostPrivateBytes | Measure-Object -Maximum).Maximum
    $Call.HostWorkingSetPeakBytes = ($Window.HostWorkingSetBytes | Measure-Object -Maximum).Maximum
    Assert-Witness $Result.Loaded $Variant $Stage
  }
  return $Result
}

function Assert-Witness ($Loaded, [string]$Variant, [string]$Stage) {
  if ('InstallerInfrastructure' -cnotin $Loaded.Helper -or 'NsisStringReader' -cnotin $Loaded.Helper) { throw "Required helpers did not load in $Stage." }
  $Fact = $Loaded | Where-Object Helper -CEQ 'NsisFileFact'
  if ($Fact -and ($Loaded | Where-Object Helper -CEQ 'NsisBranchCopy').Mvid -cne $Fact.Mvid) { throw 'File facts and branch copy did not load from the same compilation.' }
  foreach ($Item in $Loaded) {
    $Group = $Item.Helper -ceq 'NsisFileFact' ? 'NsisBranchCopy' : $Item.Helper
    $Expected = $ReleaseAssemblies | Where-Object Name -CEQ $Group
    $IsDll = $Item.Location -and $Item.Location -ieq (Join-Path $Stage $Expected.StagePath)
    if (($Variant -eq 'prebuilt' -and !$IsDll) -or ($Variant -ne 'prebuilt' -and $Item.Location)) { throw "Unexpected load path for $($Item.Helper): $($Item.Location)" }
    if ($IsDll) {
      $Hash = (Get-FileHash -LiteralPath $Item.Location).Hash
      if ($Hash -cne $Expected.Sha256) { throw "Unexpected loaded DLL hash for $($Item.Helper)" }
      $Item.DllSha256 = $Hash
    }
  }
}

function Invoke-Scenario ($Case, [string]$Route, [int]$Count, [int]$Warm, [int]$Offset) {
  $Slug = "inprocess-$($Case.Key)"
  $JsonOptions = [Text.Json.JsonDocumentOptions]::new()
  $JsonOptions.MaxDepth = 128
  $OldJson = Invoke-Child $Case stock Parity "$Slug-stock-parity" 0
  $NewJson = Invoke-Child $Case prebuilt Parity "$Slug-prebuilt-parity" 0
  $Old = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($OldJson), $null, $JsonOptions)
  $New = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($NewJson), $null, $JsonOptions)
  $OldHash = (Get-FileHash -LiteralPath $OldJson).Hash; $NewHash = (Get-FileHash -LiteralPath $NewJson).Hash
  $Parity = [ordered]@{ Route = 'inprocess'; Key = $Case.Key; Stock = $OldHash; Prebuilt = $NewHash; ByteIdentical = $OldHash -ceq $NewHash; StructurallyIdentical = [Text.Json.Nodes.JsonNode]::DeepEquals($Old, $New) }
  Save-Json $Parity "$Slug-parity.json"
  if (!$Parity.StructurallyIdentical) { throw "Full JSON parity failed for $Slug." }
  Write-Host "Full JSON parity: $Slug"

  for ($Pair = 0; $Pair -lt $Count; $Pair++) {
    $Variants = (($Pair + $Offset) % 2) ? @('prebuilt', 'stock') : @('stock', 'prebuilt')
    $LoadedSets = @{}
    foreach ($Variant in $Variants) {
      $Result = Invoke-Child $Case $Variant Timing "$Slug-$Variant-$($Pair + 1)" $Warm
      $LoadedSets[$Variant] = @($Result.Loaded.Helper)
      $Result.Key = $Case.Key; $Result.Route = $Route; $Result.Variant = $Variant; $Result.Pair = $Pair + 1
      $Result | ConvertTo-Json -Depth 14 -Compress | Add-Content -LiteralPath (Join-Path $Root 'samples.jsonl')
      Write-Host "Timing complete: $Slug-$Variant-$($Pair + 1)"
    }
    if (Compare-Object $LoadedSets.stock $LoadedSets.prebuilt -CaseSensitive) { throw "Different managed helper sets loaded in $Slug." }
  }
}

$Mutex = [Threading.Mutex]::new($false, $PerformanceMutex)
$Acquired = $false
try {
  Wait-ForPeers
  Write-Host "Waiting for performance mutex $PerformanceMutex"
  try { $Acquired = $Mutex.WaitOne([TimeSpan]::FromMinutes(30)) } catch [Threading.AbandonedMutexException] { $Acquired = $true }
  if (!$Acquired) { throw 'Timed out waiting for the performance mutex.' }
  if (Test-Path -LiteralPath $Root) { throw "Refusing to overwrite $Root" }
  $null = [IO.Directory]::CreateDirectory($Root)
  Write-Host "Performance lock acquired; evidence: $Root"
  Save-Json ([ordered]@{
      PerformanceMutex = $PerformanceMutex; OS = [Runtime.InteropServices.RuntimeInformation]::OSDescription
      PowerShell = "$($PSVersionTable.PSVersion)"; Runtime = [Environment]::Version.ToString()
      Pairs = $Pairs; WarmCalls = $WarmCalls; PollMilliseconds = $PollMilliseconds; StartedUtc = [DateTimeOffset]::UtcNow.ToString('o')
      Fixtures = $Cases
      PreparedStages = $PreparedStages; WaitedForKnownPeers = $WaitForPeerExperiments.IsPresent
    }) 'run.json'
  if ($PreparedStages) {
    $Prepared = (Get-Item -LiteralPath $PreparedStages).FullName
    $Assemblies = Get-Content -Raw -LiteralPath (Join-Path $Prepared 'release-assemblies.json') | ConvertFrom-Json
    foreach ($Dll in $Assemblies.Assemblies) {
      if (!$Dll.StagePath) { throw 'Prepared stages must be rebuilt with the common plugin layout.' }
      $Path = Join-Path $Prepared "inprocess-prebuilt/$($Dll.StagePath)"
      if ((Get-FileHash -LiteralPath $Path).Hash -cne $Dll.Sha256) { throw "Prepared DLL changed: $Path" }
    }
    foreach ($Variant in 'stock', 'prebuilt') { Copy-Item -LiteralPath (Join-Path $Prepared "inprocess-$Variant") -Destination $Root -Recurse }
    Copy-Item -LiteralPath (Join-Path $Prepared 'release-assemblies.json') -Destination $Root
  } else { & (Join-Path $PSScriptRoot 'New-ExperimentStages.ps1') -Root $Root }

  $ReleaseAssemblies = (Get-Content -Raw -LiteralPath (Join-Path $Root 'release-assemblies.json') | ConvertFrom-Json).Assemblies
  for ($Index = 0; $Index -lt $Cases.Count; $Index++) { Invoke-Scenario $Cases[$Index] $Pairs $WarmCalls $Index }
} finally {
  if ($Acquired) { $Mutex.ReleaseMutex() }
  $Mutex.Dispose()
}
