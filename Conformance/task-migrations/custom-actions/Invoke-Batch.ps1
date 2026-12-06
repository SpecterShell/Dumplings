#Requires -Version 7.4
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$BeforeRoot,
  [Parameter(Mandatory)][string]$EvidencePath,
  [switch]$Apply
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Policy.ps1"
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$source = (Resolve-Path -LiteralPath $BeforeRoot).Path
$expected = Import-PowerShellDataFile "$PSScriptRoot/Expected.psd1"
$plans = [Collections.Generic.List[hashtable]]::new()
$rows = foreach ($file in (Get-ChildItem -LiteralPath $source -File -Recurse -Filter '*.ps1' | Sort-Object FullName)) {
  $relative = [IO.Path]::GetRelativePath($source, $file.FullName)
  $id = "Tasks/" + $relative.Replace('\', '/')
  $before = [IO.File]::ReadAllText($file.FullName)
  try {
    $plan = Get-CustomActionPolicy $before
    if (!$plan) { continue }
    if (!$expected.ContainsKey($plan.Key)) { throw "No expected effects for $($plan.Key)." }
    $path = Join-Path $root $id
    $current = [IO.File]::ReadAllText($path)
    if ($current -cne $before -and $current -cne $plan.Candidate) { throw 'Task differs from both the snapshot and the proposed migration.' }
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($plan.Candidate, [ref]$null, [ref]$errors)
    if ($errors) { throw "Proposed migration has parser errors: $($errors[0].Message)" }
    $row = [pscustomobject]@{ Path = $id; Policy = $plan.Key; Enrichment = $plan.Enrich; Result = 'Pending'; Reason = $null }
    $plan.Id = $id
    $plan.Path = $path
    $plan.Source = $before
    $plan.Row = $row
    $plans.Add($plan)
    $row
  } catch {
    [pscustomobject]@{ Path = $id; Policy = $null; Enrichment = $null; Result = 'Unverified'; Reason = $_.Exception.Message }
  }
}
if (!$plans.Count) { throw 'No eligible policies in the before snapshot.' }

$container = New-PesterContainer -Path "$PSScriptRoot/Replay.Tests.ps1" -Data @{ Policies = $plans.ToArray() }
$replay = Invoke-Pester -Container $container -PassThru -Output Normal
$tests = @{}
foreach ($test in $replay.Tests) { $tests[$test.ExpandedName] = $test }
foreach ($plan in $plans) {
  $test = $tests["preserves ordered effects for $($plan.Id)"]
  if ($test.Result -ne 'Passed') {
    $plan.Row.Result = 'Unverified'
    $plan.Row.Reason = if ($test.ErrorRecord) { $test.ErrorRecord[0].Exception.Message } else { 'No passing replay result.' }
    continue
  }
  $plan.Row.Result = 'Verified'
}

# Keep nonpassing batches intact; also ensure no file was edited while replay was running.
$passed = @($plans | Where-Object { $_.Row.Result -eq 'Verified' }).Count
$gate = $replay.Result -eq 'Passed' -and $passed -eq $plans.Count
if ($Apply -and $gate) {
  foreach ($plan in $plans) {
    $current = [IO.File]::ReadAllText($plan.Path)
    if ($current -ceq $plan.Candidate) {
      $plan.Row.Result = 'AlreadyMigrated'
    } elseif ($current -ceq $plan.Source) {
      [IO.File]::WriteAllText($plan.Path, $plan.Candidate)
      $plan.Row.Result = 'Migrated'
    } else {
      $plan.Row.Result = 'Unverified'
      $plan.Row.Reason = 'Task changed during replay.'
    }
  }
}

$null = New-Item -ItemType Directory -Path $EvidencePath -Force
$report = [ordered]@{
  Scope = $rows.Count; Eligible = $plans.Count; PolicyFamilies = @($plans | Group-Object Key).Count
  Passed = $replay.PassedCount; Failed = $replay.FailedCount
  Applied = [bool]$Apply; Tasks = @($rows)
}
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $EvidencePath 'replay.json') -Encoding utf8
$rows | Group-Object Result | Format-Table Count, Name
if (!$gate) { throw 'Replay failed. No task scripts were applied; see replay.json.' }
