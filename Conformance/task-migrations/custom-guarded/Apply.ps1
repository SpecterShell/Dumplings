#Requires -Version 7.4
<#
.SYNOPSIS
  Apply only hash-matched, passing proposals from the frozen ownership inventory.
.DESCRIPTION
  This is a bulk AST migration. It never changes modules or tasks outside the inventory.
#>
param([Parameter(Mandatory)][string]$RunDirectory)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/Policy.psm1" -Force
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$inventory = @(Import-Csv (Join-Path $RunDirectory inventory.csv))
$results = @(Get-Content (Join-Path $RunDirectory results.json) -Raw | ConvertFrom-Json)
$proposed = @($inventory | Where-Object Proposed -eq True)
if ($inventory.Count -ne 74 -or $results.Count -ne $proposed.Count -or
  @($results.File | Select-Object -Unique).Count -ne $results.Count) { throw 'Incomplete ownership or result set.' }
$ready = foreach ($row in $proposed) {
  if ($row.File -notmatch '^[^/\\:]+/[^/\\:]+\.ps1$' -or $row.File.Split('/')[0] -in '.', '..') { throw 'Invalid inventory path.' }
  $result = @($results | Where-Object File -CEQ $row.File)
  if ($result.Count -ne 1 -or $result[0].Passed -isnot [bool]) { throw 'Missing comparison.' }
  if (!$result[0].Passed) { Write-Warning "Preserved failed comparison: $($row.File)"; continue }
  $before = Join-Path $RunDirectory "before/$($row.File)"
  $after = Join-Path $RunDirectory "after/$($row.File)"
  $live = Join-Path "$root/Tasks" $row.File
  if ((Get-FileHash $before).Hash -cne $row.BeforeHash -or $result[0].BeforeHash -cne $row.BeforeHash -or
    (Get-FileHash $live).Hash -cne $row.BeforeHash -or (Get-FileHash $after).Hash -cne $result[0].AfterHash) {
    throw "Source changed since comparison: $($row.File)"
  }
  $p = Get-CustomGuardedPolicy ([IO.File]::ReadAllText($before))
  if (!$p.After -or $p.After.ReplaceLineEndings("`r`n") -cne [IO.File]::ReadAllText($after)) { throw 'Proposal no longer matches the supported rewrite.' }
  [pscustomobject]@{ Source = $after; Destination = $live; File = $row.File }
}
foreach ($item in $ready) { [IO.File]::Copy($item.Source, $item.Destination, $true) }
@($ready.File) | ConvertTo-Json | Set-Content (Join-Path $RunDirectory applied.json) -Encoding utf8NoBOM
"Applied $(@($ready).Count); preserved $($inventory.Count - @($ready).Count)."
