#Requires -Version 7.4
param([Parameter(Mandatory)][ValidateRange(1, 7)][int]$Batch, [string]$BeforePath = 'Sandbox/Evidence/custom-branch-review/before')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$evidence = "$root/Sandbox/Evidence/custom-history/batch-$Batch"
$proposals = "$root/Sandbox/Evidence/custom-history/proposals.json"
$frozen = (Resolve-Path -LiteralPath $BeforePath).Path
$container = New-PesterContainer -Path "$PSScriptRoot/Replay.Tests.ps1" -Data @{ Batch = @($Batch); EvidencePath = $evidence; FixturePath = $proposals; BeforePath = $frozen }
$result = Invoke-Pester -Container $container -Output Normal -PassThru
if ($result.Result -ne 'Passed' -or $result.PassedCount -ne 10) { throw 'Batch failed; no tasks applied' }
$rows = @(Get-Content -LiteralPath $proposals -Raw | ConvertFrom-Json -AsHashtable | Where-Object Batch -EQ $Batch)
foreach ($row in $rows) {
  $path = Join-Path "$root/Tasks" $row.File
  $text = [IO.File]::ReadAllText($path)
  if ($text -cne $row.Before -and $text -cne $row.After) { throw "Concurrent task edit: $($row.File)" }
}
# Generated, verified batch transformation. All originals are checked before the first write.
foreach ($row in $rows) { [IO.File]::WriteAllText((Join-Path "$root/Tasks" $row.File), $row.After, [Text.UTF8Encoding]::new($false)) }
"Applied batch $Batch ($($rows.Count) scripts)."
