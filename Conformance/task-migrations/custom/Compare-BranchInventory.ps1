#Requires -Version 7.4
<#
.SYNOPSIS
  Compare a frozen inventory with a checkout. Hashes establish which files changed, not whether their behavior matches.
.PARAMETER SnapshotDirectory
  Output of Get-BranchInventory.ps1 -SnapshotDirectory.
.PARAMETER TaskRoot
  Task tree after the proposed migrations.
#>
param([Parameter(Mandatory)][string]$SnapshotDirectory, [string]$TaskRoot = "$PSScriptRoot/../../../Tasks")
$ErrorActionPreference = 'Stop'
$snapshot = (Resolve-Path -LiteralPath $SnapshotDirectory).Path
$root = (Resolve-Path -LiteralPath $TaskRoot).Path
$catalog = @(Import-Csv -LiteralPath "$snapshot/inventory.csv")
foreach ($row in $catalog) {
  $path = $row.File
  $before = [IO.Path]::Combine($snapshot, 'before', $path)
  if ((Get-FileHash -LiteralPath $before).Hash -cne $row.Sha256) { throw "Frozen script has changed: $path" }
  $after = [IO.Path]::Combine($root, $path)
  $hash = (Get-FileHash -LiteralPath $after).Hash
  $migrated = $hash -cne $row.Sha256
  if ($migrated) {
    $code = [IO.File]::ReadAllText($after)
    if ($code -notmatch '\bGet-DumplingsTaskUpdate\b' -or $code -match 'switch\s+-regex\s*\(\s*\$this\.Check\(|\$this\.CheckInstallerUpdates\(') {
      throw "Changed without completing the expected migration: $path"
    }
  }
  [pscustomobject]@{ File = $path; Behavior = $row.Behavior; Disposition = $migrated ? 'Migrated' : 'Unchanged'; BeforeSha256 = $row.Sha256; AfterSha256 = $hash }
}
