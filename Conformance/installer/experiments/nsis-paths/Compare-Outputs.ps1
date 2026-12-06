#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param ([Parameter(Mandatory)][string]$RunDirectory)

$ErrorActionPreference = 'Stop'
$RunDirectory = (Resolve-Path -LiteralPath $RunDirectory).Path
function Read-NativeOutput ([string]$Variant) {
  $Raw = [IO.File]::OpenRead((Join-Path $RunDirectory "$Variant/native.json.gz"))
  $Zip = [IO.Compression.GZipStream]::new($Raw, [IO.Compression.CompressionMode]::Decompress)
  try { return , ([Text.Json.Nodes.JsonNode]::Parse($Zip)) }
  finally { $Zip.Dispose() }
}
$Before = Read-NativeOutput 'baseline'
$After = Read-NativeOutput 'separated'
$Ordinal = [StringComparer]::Ordinal
$Fields = [Collections.Generic.HashSet[string]]::new($Ordinal)
foreach ($Output in $Before, $After) {
  foreach ($Entry in [Linq.Enumerable]::ToArray[Collections.Generic.KeyValuePair[string, Text.Json.Nodes.JsonNode]]($Output.AsObject())) {
    $null = $Fields.Add($Entry.Key)
  }
}
if (!$Fields.Count) { throw 'No public JSON properties were enumerated.' }
$ChangedFields = @($Fields | Where-Object {
    !$Before.ContainsKey($_) -or !$After.ContainsKey($_) -or ![Text.Json.Nodes.JsonNode]::DeepEquals($Before[$_], $After[$_])
  } | Sort-Object)
$Original = [string[]]@($Before['ExtractedFiles'] | ForEach-Object { $_.GetValue[string]() })
$Corrected = [string[]]@($After['ExtractedFiles'] | ForEach-Object { $_.GetValue[string]() })
$OriginalSet = [Collections.Generic.HashSet[string]]::new($Original, $Ordinal)
$CorrectedSet = [Collections.Generic.HashSet[string]]::new($Corrected, $Ordinal)
$Separators = [char[]]@([char]92, [char]47)
$OriginalLeaves = [string[]]@($Original | ForEach-Object { $_.Split($Separators)[-1] })
$CorrectedLeaves = [string[]]@($Corrected | ForEach-Object { $_.Split($Separators)[-1] })
[array]::Sort($OriginalLeaves, $Ordinal)
[array]::Sort($CorrectedLeaves, $Ordinal)
[ordered]@{
  PublicFields = $Fields.Count; ChangedFields = $ChangedFields
  OriginalFilePaths = $Original.Count; CorrectedFilePaths = $Corrected.Count
  RemovedPaths             = @($OriginalSet | Where-Object { !$CorrectedSet.Contains($_) }).Count
  AddedPaths               = @($CorrectedSet | Where-Object { !$OriginalSet.Contains($_) }).Count
  SameLeafFilenameMultiset = [Linq.Enumerable]::SequenceEqual[string]($OriginalLeaves, $CorrectedLeaves)
  IdenticalOperands        = (Get-FileHash -LiteralPath (Join-Path $RunDirectory 'baseline/operands.csv')).Hash -ceq
  (Get-FileHash -LiteralPath (Join-Path $RunDirectory 'separated/operands.csv')).Hash
} | ConvertTo-Json -Depth 8
