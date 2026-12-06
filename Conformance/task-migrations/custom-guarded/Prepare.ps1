#Requires -Version 7.4
<#
.SYNOPSIS
  Freeze ownership and stage grouped proposals without editing Tasks.
#>
param([Parameter(Mandatory)][string]$RunDirectory)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/Policy.psm1" -Force
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
if (Test-Path $RunDirectory) { throw 'RunDirectory must be new.' }
$null = New-Item $RunDirectory -ItemType Directory
$rows = foreach ($file in Get-ChildItem "$root/Tasks" -Filter '*.ps1' -Recurse) {
  $text = [IO.File]::ReadAllText($file.FullName)
  $p = Get-CustomGuardedPolicy $text
  if (!$p) { continue }
  $key = [IO.Path]::GetRelativePath("$root/Tasks", $file.FullName).Replace('\', '/')
  $before = Join-Path $RunDirectory "before/$key"
  $null = New-Item ([IO.Path]::GetDirectoryName($before)) -ItemType Directory -Force
  [IO.File]::Copy($file.FullName, $before)
  if ($p.After) {
    $after = Join-Path $RunDirectory "after/$key"
    $null = New-Item ([IO.Path]::GetDirectoryName($after)) -ItemType Directory -Force
    [IO.File]::WriteAllText($after, $p.After.ReplaceLineEndings("`r`n"), [Text.UTF8Encoding]::new($false))
  }
  [pscustomobject]@{ File = $key; Group = $p.Group; Proposed = [bool]$p.After; Reason = $p.Reason; BeforeHash = (Get-FileHash $before).Hash }
}
$rows | Export-Csv (Join-Path $RunDirectory inventory.csv) -NoTypeInformation -Encoding utf8NoBOM
$rows | Group-Object Group | Select-Object Count, Name
"Owned: $($rows.Count); staged: $(@($rows | Where-Object Proposed).Count)"
