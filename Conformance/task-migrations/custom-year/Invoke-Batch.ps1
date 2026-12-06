#Requires -Version 7.4
[CmdletBinding()]
param (
  [string]$EvidencePath = 'Sandbox/Evidence/custom-year/batch',
  [switch]$Apply
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Policy.ps1"
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$snapshot = "$root/Sandbox/Evidence/custom-branch-review/before"
$single = @(Import-Csv "$root/Sandbox/Evidence/custom-single/inventory.csv" | Where-Object File -like 'Altova.*')
$scope = @($single.Where({ $_.Reason -eq 'unreviewed action or control flow' }))
if ($scope.Count -ne 30 -or @($scope.File | Sort-Object -Unique).Count -ne 30 -or $single.Count -ne 33) {
  throw 'Expected 30 held Altova tasks and three handled by the original single-switch batch.'
}
if (Test-Path -LiteralPath $EvidencePath) { throw 'Choose a fresh evidence directory.' }
$evidence = (New-Item $EvidencePath -ItemType Directory).FullName
$observations = (New-Item "$evidence/observations" -ItemType Directory).FullName
Import-Module powershell-yaml

$plans = [Collections.Generic.List[hashtable]]::new()
$rows = foreach ($item in $scope) {
  $row = [ordered]@{ Path = "Tasks/$($item.File)"; Before = $item.Before; Status = 'Held'; Reason = $null }
  try {
    if ($item.File -cnotmatch '^Altova\.[A-Za-z.]+/Script\.ps1$') { throw 'Unexpected task path.' }
    $original = "$snapshot/$($item.File)"
    $live = "$root/$($row.Path)"
    if ((Get-FileHash -LiteralPath $original).Hash -cne $row.Before -or (Get-FileHash -LiteralPath $live).Hash -cne $row.Before) {
      throw 'Snapshot or worktree differs from the original hold record.'
    }
    $proposal = Get-YearProposal ([IO.File]::ReadAllText($original))
    $proposal.Id = $item.File.Split('/')[0]
    $configPath = "$root/Tasks/$($proposal.Id)/Config.yaml"
    $proposal.Config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Yaml -Ordered
    if (@($proposal.Config.WinGetIdentifier.Split('.') -ceq '2025').Count -ne 1 -or
      $proposal.Config.Keys -match '^WinGet(?:New|PackageIdentifier)') {
      throw 'Expected one configured reference year and no alternate identifier.'
    }
    $stage = "$evidence/after/$($item.File)"
    $null = New-Item (Split-Path $stage -Parent) -ItemType Directory -Force
    [IO.File]::WriteAllText($stage, $proposal.Candidate)
    $row.Staged = (Get-FileHash -LiteralPath $stage).Hash
    $row.Config = (Get-FileHash -LiteralPath $configPath).Hash
    $row.Status = 'Staged'
    $proposal.Full = $plans.Count -eq 0
    $proposal.Row = $row
    $plans.Add($proposal)
  } catch { $row.Reason = $_.Exception.Message }
  $row
}

$results = @{}
if ($plans.Count) {
  $container = New-PesterContainer -Path "$PSScriptRoot/Capture.ps1" -Data @{ Plans = $plans.ToArray(); EvidencePath = $observations }
  $replay = Invoke-Pester -Container $container -PassThru -Output Normal
  foreach ($test in $replay.Tests) { $results[$test.ExpandedName] = $test }
}
foreach ($plan in $plans) {
  $row = $plan.Row
  $test = $results["preserves policy for $($plan.Id)"]
  if ($test.Result -eq 'Passed') { $row.Status = 'Verified' }
  else {
    $row.Status = 'Held'
    $row.Reason = if ($test.ErrorRecord) { $test.ErrorRecord[0].Exception.Message } else { 'No passing replay result.' }
  }
}

if ($Apply -and @($rows.Where({ $_.Status -ne 'Verified' })).Count -eq 0) {
  foreach ($row in $rows) {
    $stage = "$evidence/after/$($row.Path.Substring(6))"
    if ((Get-FileHash -LiteralPath "$root/$($row.Path)").Hash -cne $row.Before -or
      (Get-FileHash -LiteralPath $stage).Hash -cne $row.Staged -or
      (Get-FileHash -LiteralPath "$root/$(Split-Path $row.Path -Parent)/Config.yaml").Hash -cne $row.Config) {
      $row.Status = 'Held'
      $row.Reason = 'A verified input changed during replay.'
    }
  }
  if (@($rows.Where({ $_.Status -ne 'Verified' })).Count -eq 0) {
    foreach ($row in $rows) {
      [IO.File]::Copy("$evidence/after/$($row.Path.Substring(6))", "$root/$($row.Path)", $true)
      $row.Status = 'Migrated'
    }
  }
}

[ordered]@{
  Scope = $scope.Count; Staged = $plans.Count; Passed = [int]$replay.PassedCount; Failed = [int]$replay.FailedCount
  OriginalSingleBatch = @($single.Where({ !$_.Reason }).File); Tasks = @($rows)
} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$evidence/report.json" -Encoding utf8
$rows | ForEach-Object { [pscustomobject]$_ } | Group-Object Status | Format-Table Count, Name
if (@($rows.Where({ $_.Status -eq 'Held' })).Count) { throw 'The gate did not pass for every task. See report.json.' }
