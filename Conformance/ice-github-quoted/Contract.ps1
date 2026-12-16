#Requires -Version 7.6
# SPDX-License-Identifier: MIT

. "$PSScriptRoot/../ice-github-lists/Contract.ps1"

function Test-QuotedGitHubIceConfigEqual ([string]$Actual, [string]$Expected) {
  ($Actual -replace '(?m)^StateFormat:\s*2\n', '') -ceq ($Expected -replace '(?m)^StateFormat:\s*2\n', '')
}

function Get-QuotedGitHubIcePlan ($Fixture, [string]$Source, [string]$Config, [switch]$Before) {
  $legacy = Get-GitHubIceLegacyConfig $Fixture.Task $Fixture.Repository
  $configAfter = Get-GitHubIceConfig $legacy $Fixture.Repository $Fixture.Locale
  $oldTail = Get-ReleaseListIceTail $Fixture
  $newTail = Get-ReleaseListIceTail $Fixture -Migrated
  $expectedTail = $Before ? $oldTail : $newTail
  if (!$Source.EndsWith($expectedTail, [StringComparison]::Ordinal) -or -not (Test-QuotedGitHubIceConfigEqual $Config ($Before ? $legacy : $configAfter))) {
    throw "$($Fixture.Task): script or config does not match the expected layout."
  }
  $prefix = $Source.Substring(0, $Source.Length - $expectedTail.Length)
  return @{ Before = $prefix + $oldTail; After = $prefix + $newTail; LegacyConfig = $legacy; IceConfig = $configAfter }
}
