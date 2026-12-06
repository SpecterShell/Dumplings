#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param(
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$OutputDirectory,
  [string]$Architecture,
  [string]$CaptureIds,
  [switch]$IncludeUnbranched
)

$ErrorActionPreference = 'Stop'
Add-Type -LiteralPath (Join-Path $PSScriptRoot 'HeapAnchor.cs') -CompilerOptions '/nullable:enable'
Import-Module (Join-Path $Stage 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerDiagnostics.psm1')
Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSIS.psm1')
$script:EventId = 0
$script:ObservationPath = Join-Path $OutputDirectory 'checkpoints.jsonl'
$script:Capture = if ($CaptureIds) { [int[]]$CaptureIds.Split(',') } else { @() }
$script:RecordUnbranched = $IncludeUnbranched.IsPresent

function Get-NsisHeapFrameSnapshot ([string]$Phase) {
  $names = 'Targets', 'Active', 'Queued', 'Terminal', 'LastClone', 'QueueContainers', 'TerminalContainers',
  'Shared', 'Entries', 'StringsBlock', 'Sections', 'FileSystem', 'FileHandles', 'Registry', 'Diagnostics'
  $groups = @{}
  foreach ($name in $names) {
    $groups[$name] = [Collections.Generic.HashSet[object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
  }
  $frames = @(foreach ($frame in Get-PSCallStack) {
      if ($Phase -in 'SimulationEnd', 'EarlySimulationEnd' -and $frame.FunctionName -like 'Invoke-NSISStaticSimulation*') {
        $state = $frame.GetFrameVariables()['State'].Value
        $null = $groups.Targets.Add($state)
        [ordered]@{ Simulation = $Phase; EntryCount = $state.Entries.Count }
        continue
      }
      if ($frame.FunctionName -cne 'Invoke-NSISCodeSegment') { continue }
      $variables = $frame.GetFrameVariables()
      $queue = $variables['Queue'].Value
      $terminal = $variables['TerminalPaths'].Value
      $null = $groups.Targets.Add($variables['State'].Value)
      if ($null -ne $variables['PathState'].Value) { $null = $groups.Active.Add($variables['PathState'].Value) }
      if ($null -ne $variables['BranchState'].Value) { $null = $groups.LastClone.Add($variables['BranchState'].Value) }
      $null = $groups.QueueContainers.Add($queue)
      $null = $groups.TerminalContainers.Add($terminal)
      foreach ($item in $queue) { $null = $groups.Queued.Add($item.State) }
      foreach ($item in $terminal) { $null = $groups.Terminal.Add($item.State) }
      [ordered]@{
        Segment = $variables['SegmentStart'].Value; Position = $variables['PathPosition'].Value
        Depth = $variables['PathDepth'].Value; CreatedPaths = $variables['CreatedPathCount'].Value
        Queued = $queue.Count; Terminal = $terminal.Count
      }
    })
  if (!$frames.Count) { throw "Checkpoint $Phase has no simulator frame." }

  $states = [Collections.Generic.HashSet[object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
  foreach ($role in 'Targets', 'Active', 'Queued', 'Terminal', 'LastClone') { $states.UnionWith($groups[$role]) }
  foreach ($state in $states) {
    foreach ($name in 'Path', 'Entries', 'StringsBlock', 'LanguageTables', 'VersionInfo', 'AnsiEncoding') {
      if ($null -ne $state.$name) { $null = $groups.Shared.Add($state.$name) }
    }
    foreach ($name in 'Entries', 'StringsBlock', 'Sections', 'FileSystem', 'FileHandles', 'Registry', 'Diagnostics') {
      if ($null -ne $state.$name) { $null = $groups[$name].Add($state.$name) }
    }
  }

  $anchor = [Dumplings.NsisHeap.HeapAnchor]::new()
  $counts = [ordered]@{}
  foreach ($name in $names) {
    $anchor.$name = [object[]]::new($groups[$name].Count)
    $groups[$name].CopyTo($anchor.$name)
    $counts[$name] = $groups[$name].Count
  }
  @{ Anchor = $anchor; Counts = $counts; Frames = $frames; States = $states.Count }
}

function global:Write-NsisHeapCheckpoint ([string]$Phase) {
  if ($Phase -notin 'Fork', 'PreMerge' -and !$script:RecordUnbranched) { return }
  $id = ++$script:EventId
  $sample = Get-NsisHeapFrameSnapshot -Phase $Phase
  $wantCapture = $id -in $script:Capture
  $gateName = "Local\Dumplings-NsisHeap-$PID-$id"
  if ($wantCapture) {
    [Dumplings.NsisHeap.HeapAnchor]::Current = $sample.Anchor
    $gate = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::AutoReset, $gateName)
  } else {
    # The census counts references but does not hold them through the collection.
    $sample.Anchor = $null
  }

  try {
    [GC]::Collect(2, [GCCollectionMode]::Forced, $true, $true)
    $memory = [GC]::GetGCMemoryInfo()
    $bytes = $memory.HeapSizeBytes - $memory.FragmentedBytes
    $record = [ordered]@{
      Id = $id; Phase = $Phase; StateCount = $sample.States; Groups = $sample.Counts; Frames = $sample.Frames
      PostGcOccupiedBytes = $bytes; HeapSizeBytes = $memory.HeapSizeBytes; FragmentedBytes = $memory.FragmentedBytes
    }
    [IO.File]::AppendAllText($script:ObservationPath, ($record | ConvertTo-Json -Depth 8 -Compress) + "`n")
    if ($wantCapture) {
      [IO.File]::WriteAllText((Join-Path $OutputDirectory "$id.ready"), $gateName)
      if (!$gate.WaitOne([TimeSpan]::FromMinutes(5))) { throw "Capture $id was not released in five minutes." }
    }
  } finally {
    if ($wantCapture) {
      [Dumplings.NsisHeap.HeapAnchor]::Current = $null
      $gate.Dispose()
    }
  }
}

$options = @{ Path = $Fixture }
if ($Architecture) { $options.Architecture = $Architecture }
$info = Get-NSISInfo @options
$info | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath (Join-Path $OutputDirectory 'inspect.json') -Encoding utf8
