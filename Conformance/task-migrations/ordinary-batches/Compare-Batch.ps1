#Requires -Version 7.4
<#
.SYNOPSIS
  Compare staged ordinary task lifecycles offline and return an ordered file-to-boolean map.
.PARAMETER InputDirectory
  Batch containing before/<task>/<script>.ps1 and after/<task>/<script>.ps1. Results are written to results.json.
.DESCRIPTION
  Verify every pair before grouping byte-identical masked suffix pairs. Run the ordinary fixture matrix
  once per group. A missing side, unsupported transformation, or failed replay never receives a pass.
  For -RecordCheck with enrichment, also compare runner-visible flags and logs after a required
  enrichment throws before printing, writing, messaging or submission. Detached assignments do not make this guarantee.
  This checks the planner's standard-switch migration, not arbitrary task eligibility or live providers.
#>
param ([Parameter(Mandatory)][string]$InputDirectory)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/Compare-Policy.psm1"
$dir = (Resolve-Path -LiteralPath $InputDirectory).ProviderPath
$keys = [Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
foreach ($side in 'before', 'after') {
  $tree = Join-Path $dir $side
  if (![IO.Directory]::Exists($tree)) { continue }
  foreach ($path in [IO.Directory]::EnumerateFiles($tree, '*.ps1', [IO.SearchOption]::AllDirectories)) {
    $null = $keys.Add([IO.Path]::GetRelativePath($tree, $path).Replace('\', '/'))
  }
}
$results = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
foreach ($key in $keys) { $results.Add($key, $false) }
$outputPath = Join-Path $dir 'results.json'
function Write-BatchResult { [IO.File]::WriteAllText($outputPath, (ConvertTo-Json -InputObject $results) + [Environment]::NewLine) }
Write-BatchResult
$policies = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
$groups = @{}
foreach ($key in $keys) {
  try {
    if ($key -cnotmatch '^[^/]+/[^/]+\.ps1$') { throw 'Expected <TaskName>/<ScriptName>.ps1.' }
    $p = Get-BatchReplayPolicy -BeforePath (Join-Path $dir "before/$key") -AfterPath (Join-Path $dir "after/$key")
    $signature = $p.Before + [char]0 + $p.After
    if (!$policies.ContainsKey($signature)) {
      $p.Id = $policies.Count + 1
      $policies.Add($signature, $p)
      $groups[$p.Id] = [Collections.Generic.List[string]]::new()
    }
    $groups[$policies[$signature].Id].Add($key)
  } catch { Write-Warning "${key}: $_" }
}
if ($policies.Count) {
  $config = New-PesterConfiguration
  $config.Run.Container = New-PesterContainer -Path "$PSScriptRoot/Compare-Replay.ps1" -Data @{ Policies = @($policies.Values) }
  $config.Run.PassThru = $true
  $config.TestResult.Enabled = $false
  $config.Output.Verbosity = 'None'
  $run = Invoke-Pester -Configuration $config
  if ($run.FailedContainersCount -or $run.FailedBlocksCount -or $run.Tests.Count -ne $policies.Count) {
    Write-Warning "Incomplete lifecycle replay: $($run.ErrorRecord -join '; ')"
  } else {
    foreach ($test in $run.Tests) {
      $id = $test.Data.Id
      if ($test.Result -eq 'Passed') {
        foreach ($key in $groups[$id]) { $results[$key] = $true }
      } else { Write-Warning "Policy $id ($($groups[$id][0])): $($test.ErrorRecord -join '; ')" }
    }
  }
}
Write-BatchResult
Write-Verbose "$($keys.Count) staged keys; $($policies.Count) distinct lifecycle pairs."
return $results
