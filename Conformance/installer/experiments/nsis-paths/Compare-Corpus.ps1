#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$Evidence,
  [switch]$SummaryOnly
)

$ErrorActionPreference = 'Stop'
$Evidence = (Resolve-Path -LiteralPath $Evidence).Path
$Plan = @(Get-Content -LiteralPath (Join-Path $Evidence 'plan.json') -Raw | ConvertFrom-Json)
$Ordinal = [StringComparer]::Ordinal
$Separators = [char[]]@([char]92, [char]47)

function Read-CorpusOutput ([string]$Path) {
  $Zip = [IO.Compression.GZipStream]::new([IO.File]::OpenRead($Path), [IO.Compression.CompressionMode]::Decompress)
  try { , ([Text.Json.Nodes.JsonNode]::Parse($Zip).AsObject()) }
  finally { $Zip.Dispose() }
}

function Get-CorpusPreview ($Node) {
  if ($null -eq $Node) { return $null }
  $Value = [string]$Node
  if ($Value.Length -le 260) { return $Value }
  $Value.Substring(0, 125) + ' ... ' + $Value.Substring($Value.Length - 125)
}

function Get-CorpusDelta ($Before, $After, [string]$Path) {
  if ([Text.Json.Nodes.JsonNode]::DeepEquals($Before, $After)) { return }
  if ($Before -is [Text.Json.Nodes.JsonArray] -and $After -is [Text.Json.Nodes.JsonArray] -and $Before.Count -eq $After.Count) {
    for ($i = 0; $i -lt $Before.Count; $i++) { Get-CorpusDelta -Before $Before[$i] -After $After[$i] -Path "$Path[$i]" }
    return
  }
  if ($Before -is [Text.Json.Nodes.JsonObject] -and $After -is [Text.Json.Nodes.JsonObject]) {
    $Fields = @(foreach ($Object in $Before, $After) {
        [Linq.Enumerable]::ToArray[Collections.Generic.KeyValuePair[string, Text.Json.Nodes.JsonNode]]($Object) | ForEach-Object Key
      }) | Sort-Object -CaseSensitive -Unique
    foreach ($Field in $Fields) { Get-CorpusDelta -Before $Before[$Field] -After $After[$Field] -Path "$Path.$Field" }
    return
  }
  [pscustomobject]@{ Path = $Path; Before = Get-CorpusPreview $Before; After = Get-CorpusPreview $After }
}

$Rows = @(foreach ($Case in $Plan) {
    $Folder = Join-Path (Join-Path $Evidence 'cases') $Case.Id
    $Out = [ordered]@{ Id = $Case.Id; Package = $Case.Package; File = $Case.RelativePath; Scenario = $Case.Scenario }
    foreach ($Variant in 'before', 'after') {
      $StatusPath = Join-Path $Folder "$Variant.status.json"
      $Status = if (Test-Path -LiteralPath $StatusPath -PathType Leaf) { Get-Content -LiteralPath $StatusPath -Raw | ConvertFrom-Json }
      $Out[$Variant] = if ($Status) { $Status.Status } else { 'Pending' }
      if ($Status -and $Status.Status -ne 'OK') { $Out[($Variant + 'Error')] = $Status.Error }
    }
    if ($Out.before -ne 'OK' -or $Out.after -ne 'OK') {
      [pscustomobject]$Out
      continue
    }
    $Before = Read-CorpusOutput (Join-Path $Folder 'before.json.gz')
    $After = Read-CorpusOutput (Join-Path $Folder 'after.json.gz')
    $Keys = [Collections.Generic.HashSet[string]]::new($Ordinal)
    foreach ($Node in $Before, $After) {
      foreach ($Pair in [Linq.Enumerable]::ToArray[Collections.Generic.KeyValuePair[string, Text.Json.Nodes.JsonNode]]($Node)) {
        $null = $Keys.Add($Pair.Key)
      }
    }
    if (!$Keys.Count) { throw "Could not enumerate the public fields in $($Case.Id)." }
    $Out.BeforeFields = $Before.Count
    $Out.AfterFields = $After.Count
    $Out.ComparedFields = $Keys.Count
    $Out.BeforeLocalized = [string]$Before['HasLocalizedAppsAndFeaturesEntries'] -ceq 'true'
    $Out.AfterLocalized = [string]$After['HasLocalizedAppsAndFeaturesEntries'] -ceq 'true'
    $Out.Profile = [string]$Before['ParserVersionInfo']['CatalogProfileId']
    $Out.ChangedFields = @($Keys | Where-Object {
        !$Before.ContainsKey($_) -or !$After.ContainsKey($_) -or ![Text.Json.Nodes.JsonNode]::DeepEquals($Before[$_], $After[$_])
      } | Sort-Object)
    if ('ExtractedFiles' -in $Out.ChangedFields) {
      $A = [string[]]@($Before['ExtractedFiles'] | ForEach-Object { $_.GetValue[string]() })
      $B = [string[]]@($After['ExtractedFiles'] | ForEach-Object { $_.GetValue[string]() })
      $ASet = [Collections.Generic.HashSet[string]]::new($A, $Ordinal)
      $BSet = [Collections.Generic.HashSet[string]]::new($B, $Ordinal)
      $Removed = @($ASet | Where-Object { !$BSet.Contains($_) })
      $Added = @($BSet | Where-Object { !$ASet.Contains($_) })
      $ALeaves = [string[]]@($A | ForEach-Object { $_.Split($Separators)[-1] })
      $BLeaves = [string[]]@($B | ForEach-Object { $_.Split($Separators)[-1] })
      [array]::Sort($ALeaves, $Ordinal)
      [array]::Sort($BLeaves, $Ordinal)
      $Out.ExtractedFiles = [ordered]@{
        Before = $A.Count; After = $B.Count; Removed = $Removed.Count; Added = $Added.Count
        SameLeafMultiset = [Linq.Enumerable]::SequenceEqual[string]($ALeaves, $BLeaves)
        MaxBefore        = [int](($A | ForEach-Object Length | Measure-Object -Maximum).Maximum)
        MaxAfter         = [int](($B | ForEach-Object Length | Measure-Object -Maximum).Maximum)
        RemovedExample   = @($Removed | Sort-Object Length -Descending | Select-Object -First 2 | ForEach-Object { Get-CorpusPreview $_ })
        AddedExample     = @($Added | Sort-Object Length -Descending | Select-Object -First 2 | ForEach-Object { Get-CorpusPreview $_ })
      }
    }
    $Other = @($Out.ChangedFields | Where-Object { $_ -cne 'ExtractedFiles' })
    if ($Other.Count) {
      $Out.Other = [ordered]@{}
      foreach ($Field in $Other) {
        $Out.Other[$Field] = @(Get-CorpusDelta -Before $Before[$Field] -After $After[$Field] -Path $Field | Select-Object -First 20)
      }
    }
    [pscustomobject]$Out
  })
$Paired = @($Rows | Where-Object { $_.before -eq 'OK' -and $_.after -eq 'OK' })
$Summary = [ordered]@{
  PlannedCases = $Rows.Count; PlannedPaths = @($Rows.File | Sort-Object -Unique).Count
  CompletePairs = $Paired.Count; PairedPaths = @($Paired.File | Sort-Object -Unique).Count
  Identical             = @($Paired | Where-Object { !$_.ChangedFields.Count }).Count
  ExtractedFilesOnly    = @($Paired | Where-Object { $_.ChangedFields.Count -eq 1 -and $_.ChangedFields -contains 'ExtractedFiles' }).Count
  OtherChanges          = @($Paired | Where-Object Other).Count
  StatusPairs           = @($Rows | Group-Object before, after | Select-Object Name, Count)
  CasesWithLocalizedArp = @($Paired | Where-Object { $_.BeforeLocalized -or $_.AfterLocalized } | Select-Object -ExpandProperty Id)
  Profiles              = @($Paired | Group-Object Profile | Select-Object Name, Count)
}
[ordered]@{ Summary = $Summary; Cases = $Rows } |
  ConvertTo-Json -Depth 15 | Set-Content -LiteralPath (Join-Path $Evidence 'comparison.json')
if ($SummaryOnly) { [pscustomobject]$Summary }
else { $Paired | Where-Object { $_.ChangedFields.Count } | Select-Object Id, ChangedFields, ExtractedFiles, Other }
