#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param ([Parameter(Mandatory)][string]$CaseDirectory)

$ErrorActionPreference = 'Stop'
$CaseDirectory = (Resolve-Path -LiteralPath $CaseDirectory).Path
$Baseline = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText((Join-Path $CaseDirectory 'baseline.json')))
$Instrumented = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText((Join-Path $CaseDirectory 'instrumented.json')))
if (![Text.Json.Nodes.JsonNode]::DeepEquals($Baseline, $Instrumented)) { throw "Native JSON differs: $CaseDirectory" }

function Read-SymbolIdTable ([string]$FileName, [int]$Columns) {
  $Ids = @{}
  foreach ($Line in [IO.File]::ReadLines((Join-Path $CaseDirectory $FileName))) {
    $Fields = $Line.Split([char]9)
    if ($Fields.Length -ne $Columns -or $Fields[0] -cnotmatch '\A[0-9]+\z') { throw "Invalid symbol record: $FileName" }
    for ($i = 1; $i -lt $Fields.Length; $i++) {
      $Raw = [Convert]::FromBase64String($Fields[$i])
      if ($Raw.Length % 2) { throw "Symbol is not whole UTF-16 code units: $FileName" }
    }
    $Ids[[int]$Fields[0]] = $true
  }
  $Ids
}

function Compare-Snapshot ([string]$Expected, [int]$LineNumber, [int]$Id, [hashtable]$Map) {
  $Fields = @($LineNumber, $Id) + @(foreach ($Entry in ($Map.GetEnumerator() | Sort-Object Key)) { "$($Entry.Key):$($Entry.Value)" })
  $Actual = $Fields -join [char]9
  if ($Actual -cne $Expected) {
    throw "State $Id differs at trace line $LineNumber. Expected: $Expected. Actual: $Actual."
  }
}

$Keys = Read-SymbolIdTable 'keys.tsv' 4
$Values = Read-SymbolIdTable 'values.tsv' 2
$States = @{ 0 = @{} }
$Stats = [ordered]@{ N = 0; F = 0; W = 0; D = 0; M = 0 }
$ExpectedMerges = [IO.File]::ReadAllLines((Join-Path $CaseDirectory 'merges.tsv'))
$PriorMergeChildren = [Collections.Generic.HashSet[int]]::new()
$ReusedMergeChildren = [Collections.Generic.HashSet[int]]::new()
$LineNumber = 0
$MaxSources = 0
foreach ($Line in [IO.File]::ReadLines((Join-Path $CaseDirectory 'trace.tsv'))) {
  $LineNumber++
  if ($Line -cnotmatch '\A[NFWDM](?:\t[0-9]+)+\z') { throw "Invalid trace line $LineNumber." }
  $Op, $Ids = $Line.Split([char]9)
  $Ids = [int[]]@($Ids)
  $State = $Ids[0]
  $UsedStates = switch -CaseSensitive ($Op) {
    F { $Ids[1] }
    { $_ -cin 'W', 'D' } { $State }
    M { $Ids }
  }
  foreach ($Used in $UsedStates) {
    if ($PriorMergeChildren.Contains($Used)) { $null = $ReusedMergeChildren.Add($Used) }
  }
  switch -CaseSensitive ($Op) {
    N {
      if ($Ids.Count -ne 1 -or $States.ContainsKey($State)) { throw "Invalid N at $LineNumber." }
      $States[$State] = @{}
    }
    F {
      if ($Ids.Count -ne 2 -or $States.ContainsKey($State) -or !$States.ContainsKey($Ids[1])) { throw "Invalid F at $LineNumber." }
      $States[$State] = $States[$Ids[1]].Clone()
    }
    W {
      if ($Ids.Count -ne 3 -or !$States.ContainsKey($State) -or !$Keys.ContainsKey($Ids[1]) -or !$Values.ContainsKey($Ids[2])) { throw "Invalid W at $LineNumber." }
      $States[$State][$Ids[1]] = $Ids[2]
    }
    D {
      if ($Ids.Count -ne 2 -or !$States.ContainsKey($State) -or !$States[$State].ContainsKey($Ids[1])) { throw "Invalid or ineffective D at $LineNumber." }
      $States[$State].Remove($Ids[1])
    }
    M {
      if ($Ids.Count -lt 2 -or !$States.ContainsKey($State) -or $Stats.M -ge $ExpectedMerges.Count) { throw "Invalid M at $LineNumber." }
      foreach ($Source in $Ids) { if (!$States.ContainsKey($Source)) { throw "Unknown merge state $Source at $LineNumber." } }
      $Result = $States[$Ids[1]].Clone()
      foreach ($Key in @($Result.Keys)) {
        for ($i = 2; $i -lt $Ids.Count; $i++) {
          $Other = $States[$Ids[$i]]
          if (!$Other.ContainsKey($Key) -or $Other[$Key] -ne $Result[$Key]) {
            $Result.Remove($Key)
            break
          }
        }
      }
      Compare-Snapshot -Expected $ExpectedMerges[$Stats.M] -LineNumber $LineNumber -Id $State -Map $Result
      $States[$State] = $Result
      for ($i = 1; $i -lt $Ids.Count; $i++) {
        if ($Ids[$i] -ne $State) { $null = $PriorMergeChildren.Add($Ids[$i]) }
      }
      $MaxSources = [Math]::Max($MaxSources, $Ids.Count - 1)
    }
  }
  $Stats[$Op]++
}
if ($Stats.M -ne $ExpectedMerges.Count) { throw 'Wrong number of merge checkpoints.' }
$ExpectedFinal = [IO.File]::ReadAllLines((Join-Path $CaseDirectory 'final.tsv'))
if ($ExpectedFinal.Count -ne 1) { throw 'Expected one final registry checkpoint from the native simulation.' }
$FinalId = [int]$ExpectedFinal[0].Split([char]9)[1]
Compare-Snapshot -Expected $ExpectedFinal[0] -LineNumber $LineNumber -Id $FinalId -Map $States[$FinalId]

$Attribution = [IO.File]::ReadAllLines((Join-Path $CaseDirectory 'attribution.tsv'))
if ($Attribution.Count -ne $LineNumber) { throw 'Attribution must align to every operation.' }
$Summary = [ordered]@{
  Case                       = Split-Path -Leaf $CaseDirectory
  Operations = $Stats; Keys = $Keys.Count; Values = $Values.Count
  FinalValues = $States[$FinalId].Count; MaxMergeSources = $MaxSources
  NonTargetMergeInputsReused = $ReusedMergeChildren.Count
  OutsideOpcodeWrites        = @($Attribution -cmatch '\toutside-opcode\z').Count
  FullNativeJsonParity       = $true
}
$Summary | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $CaseDirectory 'verification.json')
[pscustomobject]$Summary
