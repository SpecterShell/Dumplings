#Requires -Version 7.4
# SPDX-License-Identifier: MIT
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$OutputDirectory,
  [ValidateSet('DBeaver', 'Tencent')][string[]]$Fixture = @('DBeaver', 'Tencent'),
  [string]$FixtureRoot = $env:DUMPLINGS_TEST_FIXTURE_ROOT,
  [switch]$CensusOnly,
  [switch]$Resume,
  [switch]$VerifyOriginal
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$repo = (Resolve-Path "$PSScriptRoot/../../../..").Path
if (!$FixtureRoot) { $FixtureRoot = Join-Path $repo '../Dumplings-TestFixtures' }
$fixtureSpecs = @{
  DBeaver = @{
    Path   = 'Installers/NSIS/DBeaver.DBeaver.Community/26.1.3/dbeaver-ce-26.1.3-windows-x86_64.exe'
    Hash   = 'DF3E522E3DBD4E6A7F91DCD8E422A0BE13220D2E895A681B5B6732ADB518297D'
    Length = 116749784
  }
  Tencent = @{
    Path              = 'Installers/NSIS/Tencent.TencentMeeting/3.44.10.457/TencentMeeting_3.44.10.457_x64.exe'
    Hash              = '91C02F0877B83052B4D2C0C20736ED1CA6DBC64F5FB09DA3911A5DE91A51BD93'
    Length            = 293533872
    Architecture      = 'x64'
    IncludeUnbranched = $true
  }
}
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$original = Join-Path $output 'original-stage'
$stage = Join-Path $output 'instrumented-stage'
$relative = 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSISSimulation.psm1'
$target = Join-Path $PSScriptRoot 'Invoke-NsisHeapTarget.ps1'
$pwsh = Join-Path $PSHOME 'pwsh.exe'

function Get-PatchedText ([string]$Text, [string]$Anchor, [string]$Replacement) {
  $position = $Text.IndexOf($Anchor, [StringComparison]::Ordinal)
  if ($position -lt 0 -or $position -ne $Text.LastIndexOf($Anchor, [StringComparison]::Ordinal)) {
    throw "Expected one instrumentation anchor: $Anchor"
  }
  $Text.Substring(0, $position) + $Replacement + $Text.Substring($position + $Anchor.Length)
}

if (!$Resume) {
  if (Test-Path -LiteralPath $output) { throw "Run directory already exists: $output" }
  $null = New-Item -ItemType Directory -Path $output
  $null = & (Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin Installer.NSIS.InProcess -Destination $original
  Copy-Item -LiteralPath $original -Destination $stage -Recurse
  $dst = Join-Path $stage $relative
  $text = [IO.File]::ReadAllText($dst)
  $eol = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
  $fork = '            $Queue.Enqueue([pscustomobject]@{ State = $BranchState; Position = $NextPosition; Steps = $PathSteps; Depth = $PathDepth + 1 })' + $eol + '          }'
  $text = Get-PatchedText -Text $text -Anchor $fork -Replacement ($fork + $eol + "          Write-NsisHeapCheckpoint 'Fork'")
  $merge = '    Merge-NSISExecutionStates -Target $State -State ([pscustomobject[]]@($TerminalPaths.State)) -InitialConditionalReasons $InitialConditionalReasons'
  $text = Get-PatchedText -Text $text -Anchor $merge -Replacement ("    Write-NsisHeapCheckpoint 'PreMerge'" + $eol + $merge)
  $segmentEnd = '  $Outcomes = [string[]]@($TerminalPaths.Outcome | Select-Object -Unique)'
  $text = Get-PatchedText -Text $text -Anchor $segmentEnd -Replacement ('  if (!$HadFork) { Write-NsisHeapCheckpoint ''SegmentExit'' }' + $eol + $segmentEnd)
  $earlyReturn = '      $State.InformationalDiagnosticMessages.Add("Full section simulation was skipped after deterministic uninstall metadata was recovered because the validated NSIS command table contains $($State.Entries.Count) entries.")'
  $text = Get-PatchedText -Text $text -Anchor $earlyReturn -Replacement ($earlyReturn + $eol + "      Write-NsisHeapCheckpoint 'EarlySimulationEnd'")
  $simEnd = @('    return [pscustomobject]@{', '      State       = $State', '      Layout      = $Layout', '      HeaderData  = $HeaderData', '      Metadata    = Complete-NSISMetadata -State $State', '      IsEarlyExit = $false') -join $eol
  $text = Get-PatchedText -Text $text -Anchor $simEnd -Replacement ("    Write-NsisHeapCheckpoint 'SimulationEnd'" + $eol + $simEnd)
  [IO.File]::WriteAllText($dst, $text)
  Get-ChildItem -LiteralPath $original -File -Recurse | Sort-Object FullName | ForEach-Object {
    @{ Path = [IO.Path]::GetRelativePath($original, $_.FullName); SHA256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
  } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $output 'original-stage-sha256.json') -Encoding utf8
} elseif (!(Test-Path -LiteralPath (Join-Path $stage $relative) -PathType Leaf)) {
  throw "Cannot resume without an instrumented stage: $stage"
}

if (!$CensusOnly) {
  $artifacts = Join-Path $output 'dotnet'
  & dotnet build (Join-Path $PSScriptRoot 'NsisHeap.csproj') -c Release --artifacts-path $artifacts
  $analyzer = Join-Path $artifacts 'bin/NsisHeap/release/NsisHeap.dll'
  if (!(Test-Path -LiteralPath $analyzer -PathType Leaf)) { throw "Missing ClrMD analyzer: $analyzer" }
}

function Get-TargetArgument ($StagePath, $ResultDirectory, $InputPath, $Spec, $Ids) {
  '-NoProfile', '-NonInteractive', '-File', $target, '-Stage', $StagePath, '-Fixture', $InputPath, '-OutputDirectory', $ResultDirectory
  if ($Spec.Architecture) { '-Architecture', $Spec.Architecture }
  if ($Spec.IncludeUnbranched) { '-IncludeUnbranched' }
  if ($Ids) { '-CaptureIds', ($Ids -join ',') }
}

function Test-InspectionParity ($Reference, $Candidate) {
  $a = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($Reference))
  $b = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($Candidate))
  if (![Text.Json.Nodes.JsonNode]::DeepEquals($a, $b)) { throw "Inspection JSON mismatch: $Reference vs $Candidate" }
}

foreach ($name in $Fixture) {
  $spec = $fixtureSpecs[$name]
  $item = Get-Item -LiteralPath (Join-Path $FixtureRoot $spec.Path)
  if ($item.Length -ne $spec.Length -or (Get-FileHash -LiteralPath $item.FullName).Hash -cne $spec.Hash) { throw "Fixture mismatch: $($item.FullName)" }
  $work = (New-Item -Path (Join-Path $output $name) -ItemType Directory -Force).FullName
  $census = Join-Path $work 'census'
  $inspection = Join-Path $census 'inspect.json'
  if (!(Test-Path -LiteralPath $inspection -PathType Leaf)) {
    $null = New-Item -Path $census -ItemType Directory
    $arguments = Get-TargetArgument -StagePath $stage -ResultDirectory $census -InputPath $item.FullName -Spec $spec
    & $pwsh @arguments
  }
  $observations = @(Get-Content -LiteralPath (Join-Path $census 'checkpoints.jsonl') | ConvertFrom-Json)
  $forks = @($observations | Where-Object Phase -EQ 'Fork')
  $merges = @($observations | Where-Object Phase -EQ 'PreMerge')
  if (!$observations.Count) { throw "No simulator checkpoint was observed for $name." }
  $selection = [ordered]@{
    PeakStates = $observations | Sort-Object @{e = 'StateCount'; Descending = $true }, Id | Select-Object -First 1
    PeakPostGc = $observations | Sort-Object @{e = 'PostGcOccupiedBytes'; Descending = $true }, Id | Select-Object -First 1
  }
  if ($forks.Count) { $selection.FirstFork = $forks[0] }
  if ($merges.Count) {
    $selection.PreMerge = $merges | Sort-Object @{e = { $_.Groups.Terminal }; Descending = $true }, @{e = 'StateCount'; Descending = $true }, Id | Select-Object -First 1
  }
  $selection | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $work 'selection.json') -Encoding utf8
  "$name census: $($forks.Count) fork, $($merges.Count) pre-merge, $($selection.PeakStates.StateCount) peak distinct state roots."
  if ($CensusOnly) { continue }

  $captureDir = (New-Item -Path (Join-Path $work 'capture') -ItemType Directory).FullName
  $ids = @($selection.Values.Id | Sort-Object -Unique)
  $start = [Diagnostics.ProcessStartInfo]::new($pwsh)
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardOutput = $true
  $start.RedirectStandardError = $true
  $arguments = Get-TargetArgument -StagePath $stage -ResultDirectory $captureDir -InputPath $item.FullName -Spec $spec -Ids $ids
  foreach ($arg in $arguments) { $start.ArgumentList.Add($arg) }
  $process = [Diagnostics.Process]::Start($start)
  $stdout = $process.StandardOutput.ReadToEndAsync()
  $stderr = $process.StandardError.ReadToEndAsync()
  try {
    foreach ($id in $ids) {
      $ready = Join-Path $captureDir "$id.ready"
      $clock = [Diagnostics.Stopwatch]::StartNew()
      while (!(Test-Path -LiteralPath $ready -PathType Leaf) -and !$process.HasExited -and $clock.Elapsed.TotalMinutes -lt 5) {
        Start-Sleep -Milliseconds 100
      }
      if (!(Test-Path -LiteralPath $ready -PathType Leaf)) { throw "Checkpoint $id did not park for $name." }
      $gate = [Threading.EventWaitHandle]::OpenExisting("Local\Dumplings-NsisHeap-$($process.Id)-$id")
      try {
        & dotnet $analyzer $process.Id (Join-Path $PSHOME 'mscordaccore.dll') (Join-Path $captureDir "$id-heap.json")
      } finally {
        $null = $gate.Set()
        $gate.Dispose()
      }
    }
    if (!$process.WaitForExit(300000) -or $process.ExitCode -ne 0) { throw "Capture child did not complete cleanly for $name." }
  } finally {
    if (!$process.HasExited) { $process.Kill(); $process.WaitForExit() }
    [IO.File]::WriteAllText((Join-Path $captureDir 'stdout.txt'), $stdout.GetAwaiter().GetResult())
    [IO.File]::WriteAllText((Join-Path $captureDir 'stderr.txt'), $stderr.GetAwaiter().GetResult())
    $process.Dispose()
  }
  $actual = @(Get-Content -LiteralPath (Join-Path $captureDir 'checkpoints.jsonl') | ConvertFrom-Json)
  if ($actual.Count -ne $observations.Count) { throw "Checkpoint count changed for $name." }
  for ($i = 0; $i -lt $actual.Count; $i++) {
    foreach ($field in 'Phase', 'StateCount', 'Groups', 'Frames') {
      if (($actual[$i].$field | ConvertTo-Json -Depth 8 -Compress) -cne ($observations[$i].$field | ConvertTo-Json -Depth 8 -Compress)) {
        throw "Checkpoint $($actual[$i].Id) $field changed for $name."
      }
    }
  }
  foreach ($id in $ids) {
    $report = Get-Content -LiteralPath (Join-Path $captureDir "$id-heap.json") -Raw | ConvertFrom-Json
    if ($report.StateCount -ne $actual[$id - 1].StateCount) { throw "CLR and simulator state counts disagree at checkpoint $id for $name." }
  }
  Test-InspectionParity $inspection (Join-Path $captureDir 'inspect.json')
  if ($VerifyOriginal) {
    $unprobed = (New-Item -Path (Join-Path $work 'original') -ItemType Directory).FullName
    $arguments = Get-TargetArgument -StagePath $original -ResultDirectory $unprobed -InputPath $item.FullName -Spec $spec
    & $pwsh @arguments
    Test-InspectionParity (Join-Path $unprobed 'inspect.json') $inspection
  }
  "$name captured checkpoint(s) $($ids -join ', ') with inspection parity."
}
