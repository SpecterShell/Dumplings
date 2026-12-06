#Requires -Version 7.4
[CmdletBinding()]
param([string]$BaselinePath)

$ErrorActionPreference = 'Stop'
if (!$BaselinePath) { $BaselinePath = "$PSScriptRoot/../../../Sandbox/Evidence/direct-tracking" }
$BaselinePath = (Resolve-Path -LiteralPath $BaselinePath).Path
$out = "$BaselinePath/etag"
$plan = "$out/bulk-plan.csv"
$hash = (Get-FileHash -LiteralPath $plan).Hash
$groups = @(Import-Csv -LiteralPath $plan | Where-Object Disposition -eq 'Migrated' | Group-Object Group)
if (!$groups.Count) { throw 'No staged lifecycle groups.' }
$container = New-PesterContainer -Path "$PSScriptRoot/Replay.Tests.ps1" -Data @{ BaselinePath = $BaselinePath; EvidencePath = $out; BulkPlan = $plan }
$config = New-PesterConfiguration
$config.Run.Container = $container
$config.Run.PassThru = $true
$config.TestResult.Enabled = $false
$replay = Invoke-Pester -Configuration $config
if ($replay.FailedCount -or $replay.PassedCount -ne $groups.Count -or (Get-FileHash -LiteralPath $plan).Hash -cne $hash) {
  throw 'Staged lifecycle comparisons failed or the plan changed.'
}
$groups | ForEach-Object { [pscustomobject]@{ Group = $_.Name; PlanHash = $hash } } |
  Export-Csv -LiteralPath "$out/bulk-passed.csv" -NoTypeInformation -Encoding utf8
