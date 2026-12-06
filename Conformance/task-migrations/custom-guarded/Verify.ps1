#Requires -Version 7.4
<#
.SYNOPSIS
  Verify applied bytes, preserved owned scripts, snapshot agreement, syntax and whitespace.
#>
param([Parameter(Mandatory)][string]$RunDirectory)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$rows = @(Import-Csv (Join-Path $RunDirectory inventory.csv))
$applied = @(Get-Content (Join-Path $RunDirectory applied.json) -Raw | ConvertFrom-Json)
$snapshotMatches = 0
$checks = foreach ($row in $rows) {
  $live = Join-Path "$root/Tasks" $row.File
  $expected = if ($row.File -cin $applied) { Join-Path $RunDirectory "after/$($row.File)" } else { Join-Path $RunDirectory "before/$($row.File)" }
  if ((Get-FileHash $live).Hash -cne (Get-FileHash $expected).Hash) { throw "Unexpected live changes: $($row.File)" }
  $snapshot = Join-Path "$root/Sandbox/Evidence/custom-branch-review/before" $row.File
  $snapshotMatch = (Test-Path $snapshot) -and (Get-FileHash $snapshot).Hash -ceq $row.BeforeHash
  if ($snapshotMatch) { $snapshotMatches++ }
  $errors = $null
  $null = [Management.Automation.Language.Parser]::ParseFile($live, [ref]$null, [ref]$errors)
  if ($errors) { throw "Syntax errors: $($row.File): $errors" }
  [pscustomobject]@{ File = $row.File; Applied = $row.File -cin $applied; SnapshotMatch = $snapshotMatch; Syntax = 'pass' }
}
$paths = @('Conformance/task-migrations/custom-guarded') + @($applied | ForEach-Object { "Tasks/$_" })
& git -C $root diff --check -- @paths
if ($LASTEXITCODE) { throw 'Scoped whitespace check failed.' }
$checks | Export-Csv (Join-Path $RunDirectory verification.csv) -NoTypeInformation -Encoding utf8NoBOM
"Verified $($rows.Count) scripts; $($applied.Count) migrated; $($rows.Count - $applied.Count) preserved; $snapshotMatches original snapshot matches; scoped diff check passed."
