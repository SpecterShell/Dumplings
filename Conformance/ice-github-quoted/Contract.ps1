#Requires -Version 7.4
# SPDX-License-Identifier: MIT

. "$PSScriptRoot/../ice-github-lists/Contract.ps1"

function Get-QuotedGitHubIcePlan ($Fixture, [string]$Source, [string]$Config, [switch]$Before) {
  $legacy = Get-GitHubIceLegacyConfig $Fixture.Task $Fixture.Repository
  $configAfter = Get-GitHubIceConfig $legacy $Fixture.Repository $Fixture.Locale
  $oldTail = Get-ReleaseListIceTail $Fixture
  $newTail = Get-ReleaseListIceTail $Fixture -Migrated
  $expectedTail = $Before ? $oldTail : $newTail
  if (!$Source.EndsWith($expectedTail, [StringComparison]::Ordinal) -or $Config -cne ($Before ? $legacy : $configAfter)) {
    throw "$($Fixture.Task): script or config does not match the expected layout."
  }
  $prefix = $Source.Substring(0, $Source.Length - $expectedTail.Length)
  return @{ Before = $prefix + $oldTail; After = $prefix + $newTail; LegacyConfig = $legacy; IceConfig = $configAfter }
}
