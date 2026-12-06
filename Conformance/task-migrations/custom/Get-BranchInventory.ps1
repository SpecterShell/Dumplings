#Requires -Version 7.4
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
  Inventory legacy checks by branch behavior. Optionally freeze the scripts for offline replay.
.PARAMETER TaskRoot
  Task tree to inspect, including alternate scripts.
.PARAMETER SnapshotDirectory
  A new directory for the before tree and CSV. Omit for a read-only inventory.
#>
param([string]$TaskRoot = "$PSScriptRoot/../../../Tasks", [string]$SnapshotDirectory)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $TaskRoot).ProviderPath
if ($SnapshotDirectory) {
  $snapshot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SnapshotDirectory)
  if (Test-Path -LiteralPath $snapshot) { throw "Snapshot already exists: $snapshot" }
  $null = [IO.Directory]::CreateDirectory($snapshot)
}
$paths = @(rg -il 'switch\s+-regex\s*\(\s*\$this\.Check\(|\$this\.CheckInstallerUpdates\(' $root -g '*.ps1')
if ($LASTEXITCODE -gt 1) { throw 'Cannot enumerate task scripts.' }
[array]::Sort($paths, [StringComparer]::Ordinal)
$rows = foreach ($path in $paths) {
  $errors = $null
  $ast = [Parser]::ParseFile($path, [ref]$null, [ref]$errors)
  if ($errors) { throw "Cannot classify ${path}: $errors" }
  $checks = @($ast.FindAll({ param($n)
        $n -is [SwitchStatementAst] -and $n.Condition.Extent.Text -ieq '$this.Check()'
      }, $true))
  $policy = if (!$checks.Count) { 'Installer tracking' }
  elseif ($checks.Count -ne 1) { 'Multiple checks' }
  else {
    $switch = $checks[0]
    $patterns = @($switch.Clauses.Item1 | ForEach-Object { $_.Extent.Text.Trim("'") })
    if ($patterns.Count -eq 1 -and $patterns[0] -eq 'Updated| Rollbacked') { 'Literal-space rollback predicate' }
    elseif ($patterns.Count -eq 1 -and $switch.Default -and $switch.Extent.Text -match '\$this\.Config\.WinGetNewPackageIdentifier\s*=.*?20\\d') { 'New package identifier and locale name on year rollover' }
    elseif ($patterns.Count -eq 1 -and $switch.Default) { 'Changed binary: version movement or same-version rebuild' }
    elseif ($patterns.Count -eq 1) { 'Nonterminal version check with a second change detector' }
    elseif ($patterns.Count -eq 5 -and $patterns[-1] -like '*$OldReleases.Contains*') { 'Release history and notification suppression' }
    elseif ($patterns -like "*Contains('Changed')*") { 'Changed-only PR policy' }
    elseif ($patterns.Count -eq 4 -and $patterns[-1] -eq 'Changed|Updated') { 'Multiple submission destinations and final message' }
    elseif ($patterns.Count -eq 2 -or $patterns[0] -eq 'New|Changed|Updated|Rollbacked') { 'Alternative write, notify or submit policy' }
    elseif (($patterns -join ';') -ceq 'New|Changed|Updated;Changed|Updated;Updated') { 'Standard predicates with guarded or nonstandard effects' }
    elseif ($patterns -contains '{ $true }') { 'Always close the release reader between effects' }
    elseif ($patterns -contains 'Changed| Updated') { 'Literal-space message predicate' }
    else { 'Other custom flow' }
  }
  $relative = [IO.Path]::GetRelativePath($root, $path).Replace('\', '/')
  if ($SnapshotDirectory) {
    $destination = [IO.Path]::Combine($snapshot, 'before', $relative)
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
    [IO.File]::Copy($path, $destination)
  }
  [pscustomobject]@{ File = $relative; Behavior = $policy; Checks = $checks.Count; Sha256 = (Get-FileHash -LiteralPath $path).Hash }
}
if ($SnapshotDirectory) { $rows | Export-Csv -LiteralPath (Join-Path $snapshot inventory.csv) -NoTypeInformation }
$rows
