#Requires -Version 7.4
param([string]$BeforePath = 'Sandbox/Evidence/custom-branch-review/before')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$PSScriptRoot/Tools.ps1"
$rows = @(foreach ($file in Get-ChildItem -LiteralPath (Join-Path $root $BeforePath) -Recurse -Filter '*.ps1') {
    $source = [IO.File]::ReadAllText($file.FullName)
    $switch = Get-HistorySwitch $source
    if (-not $switch) { continue }
    $relative = [IO.Path]::GetRelativePath((Join-Path $root $BeforePath), $file.FullName).Replace('\', '/')
    $live = Join-Path "$root/Tasks" $relative
    if (-not [IO.File]::Exists($live)) { throw "Missing task: $relative" }
    if ([IO.File]::ReadAllText($live) -cne $source) { throw "Concurrent edit or nonbaseline task: $relative" }
    [ordered]@{ File = $relative; Batch = 0; Before = $source; After = Convert-HistoryScript $source }
  })
$rows = @($rows | Sort-Object { $_.File })
if ($rows.Count -ne 70) { throw "Expected exactly 70 switches, found $($rows.Count)" }
$inventory = @(Get-Content -LiteralPath "$PSScriptRoot/inventory.json" -Raw | ConvertFrom-Json)
if (Compare-Object $inventory @($rows.File)) { throw 'The matching cohort differs from the owned inventory' }
for ($i = 0; $i -lt $rows.Count; $i++) { $rows[$i].Batch = 1 + [int][math]::Floor($i / 10) }
$destination = Join-Path $root 'Sandbox/Evidence/custom-history/proposals.json'
if (Test-Path -LiteralPath $destination) { throw 'Frozen proposals already exist; preserve the verified ledger' }
$null = New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($destination)) -Force
$rows | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $destination -Encoding utf8
"Prepared $($rows.Count) scripts in seven batches; no tasks changed."
