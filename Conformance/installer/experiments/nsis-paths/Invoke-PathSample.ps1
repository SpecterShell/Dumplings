#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param (
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$Config,
  [string]$Observation,
  [string]$Members
)

$ErrorActionPreference = 'Stop'
$Facade = Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSIS.psm1') -PassThru
$InputData = Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json -AsHashtable
$Options = $InputData.Options
$Options.Path = $InputData.Path

$Allocated = [GC]::GetTotalAllocatedBytes($true)
$Tick = [Diagnostics.Stopwatch]::GetTimestamp()
$Result = Get-NSISInfo @Options
$Elapsed = [Diagnostics.Stopwatch]::GetElapsedTime($Tick).TotalMilliseconds
$Allocated = [GC]::GetTotalAllocatedBytes($true) - $Allocated
$Process = [Diagnostics.Process]::GetCurrentProcess()
$Process.Refresh()
[pscustomobject]@{
  ParseMs = $Elapsed; AllocatedBytes = $Allocated
  PeakWorkingSetBytes    = $Process.PeakWorkingSet64
  PeakPrivateCommitBytes = $Process.PeakPagedMemorySize64
} | ConvertTo-Json -Compress

if (!$Observation) { return }
# Nothing below this point contributes to the recorded measurement.
$State = & $Facade { $Script:NsisPathProbeState }
$Anchor = '\nxui\app\nxres\'
$Comparer = [StringComparer]::OrdinalIgnoreCase
$Archive = [Collections.Generic.HashSet[string]]::new($Comparer)
if ($Members) {
  foreach ($Member in [IO.File]::ReadLines($Members)) {
    $At = $Member.IndexOf($Anchor, [StringComparison]::OrdinalIgnoreCase)
    if ($At -ge 0) { $null = $Archive.Add($Member.Substring($At + $Anchor.Length)) }
  }
}
$Matched = [Collections.Generic.HashSet[string]]::new($Comparer)
$Unmatched = 0
$Files = 0
$Longest = ''
$MaxComponents = 0
$MaxNxres = 0
$NxresFiles = 0
$Samples = [ordered]@{}
foreach ($Record in $State.FileSystem.Values) {
  $Path = [string]$Record.Path
  if ($Path.Length -gt $Longest.Length) { $Longest = $Path }
  $MaxComponents = [Math]::Max($MaxComponents, $Path.Split('\', [StringSplitOptions]::RemoveEmptyEntries).Length)
  $MaxNxres = [Math]::Max($MaxNxres, [regex]::Matches($Path, '(?i)(?:^|\\)nxres(?=\\|$)').Count)
  if (!$Record.Exists -or $Record.IsDirectory) { continue }
  $Files++
  $At = $Path.IndexOf($Anchor, [StringComparison]::OrdinalIgnoreCase)
  if ($At -lt 0) { continue }
  $NxresFiles++
  $Tail = $Path.Substring($At + $Anchor.Length)
  if ($Archive.Contains($Tail)) { $null = $Matched.Add($Tail) } else { $Unmatched++ }
  $Leaf = $Path.Substring($Path.LastIndexOf('\') + 1)
  if ($Leaf -in 'resources.fb', 'add_meeting_btn_bkg.svg', 'app_box_together_icon.svg') {
    $Samples[$Leaf] = @{
      TailMatchesCatalog = $Archive.Contains($Tail); Length = $Path.Length
      Preview = if ($Path.Length -gt 230) { $Path.Substring(0, 112) + ' ... ' + $Path.Substring($Path.Length - 112) } else { $Path }
    }
  }
}
[ordered]@{
  ProjectedPaths = $State.FileSystem.Count; PresentFiles = $Files
  MaxUtf16Units = $Longest.Length; MaxComponents = $MaxComponents; MaxNxresComponents = $MaxNxres
  NxresFiles = $NxresFiles; ArchiveNxresPaths = $Archive.Count; MatchingDistinctSuffixes = $Matched.Count
  UnmatchedProjectedFiles = $Unmatched; Samples = $Samples
} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Observation 'paths.json')

$Simulator = Get-Module -Name NSISSimulation -All
& $Simulator {
  param ($State)
  $Saved = (Get-NSISVariableLayout -State $State).SavedOutDir
  for ($i = 0; $i -lt $State.Entries.Count; $i++) {
    $Entry = $State.Entries[$i]
    $Kind = if ($Entry.Opcode -eq $Script:NSIS_OPCODE_CREATE_DIR -and $Entry.Values[2] -ne 0) { 'SetOutPath' }
    elseif ($Entry.Opcode -eq $Script:NSIS_OPCODE_ASSIGN_VAR -and $Entry.Values[1] -eq $Saved) { 'AssignSavedOutDir' }
    if (!$Kind) { continue }
    $Operand = if ($Kind -eq 'SetOutPath') { $Entry.Values[1] } else { $Entry.Values[2] }
    [pscustomobject]@{
      Index = $i; RawOpcode = $Entry.RawOpcode; Kind = $Kind; Offset = $Operand
      SetFlagOrDestination = $Entry.Values[$Kind -eq 'SetOutPath' ? 2 : 1]
      Operand              = Get-NSISSymbolicString -State $State -RelativeOffset $Operand
    }
  }
} $State | Export-Csv -LiteralPath (Join-Path $Observation 'operands.csv') -NoTypeInformation

$Stream = [IO.File]::Create((Join-Path $Observation 'native.json.gz'))
$Writer = [IO.StreamWriter]::new([IO.Compression.GZipStream]::new($Stream, [IO.Compression.CompressionMode]::Compress))
try { $Writer.Write(($Result | ConvertTo-Json -Depth 100 -Compress -WarningAction Stop)) }
finally { $Writer.Dispose() }
