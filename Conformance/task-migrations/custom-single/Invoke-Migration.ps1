#Requires -Version 7.4
[CmdletBinding()]
param(
  [ValidateSet('Prepare', 'Verify', 'Apply', 'Audit')][string]$Phase = 'Prepare',
  [ValidateRange(0, 99)][int]$Batch,
  [ValidateRange(1, 32)][int]$BatchSize = 24
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$inputRoot = "$root/Sandbox/Evidence/custom-branch-review"
$evidence = "$root/Sandbox/Evidence/custom-single"
$index = "$evidence/inventory.csv"
. "$PSScriptRoot/Policy.ps1"

function Get-Digest([string]$Path) {
  (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Get-RuntimeDigest {
  $files = @(
    Get-ChildItem "$root/Modules/Dumplings.Plugins" -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1', '*.dll' |
      Where-Object FullName -NotMatch '[\\/](?:Tests|\.git)[\\/]'
    Get-ChildItem "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels" -File -Filter '*.ps1'
    Get-ChildItem $PSScriptRoot -File -Filter '*.ps1'
    Get-Item "$PSScriptRoot/../custom/NativeReplay.ps1"
  )
  $manifest = ($files | Sort-Object FullName | ForEach-Object { "$(Get-Digest $_.FullName) $($_.FullName)" }) -join [char]10
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($manifest)))
}

function Get-SinglePaths($File) {
  if ($File -notmatch '\A[^/\\:]+/Script(?:\.[^/\\:]+)?\.ps1\z' -or $File.Split('/')[0] -in '.', '..') {
    throw "Invalid task path: $File"
  }
  @{
    Original = "$inputRoot/before/$File"
    Live     = "$root/Tasks/$File"
    Staged   = "$evidence/batch-$('{0:00}' -f $Batch)/after/$File"
  }
}

if ($Phase -eq 'Prepare') {
  if (Test-Path -LiteralPath $index) { throw 'Inventory already exists; preserve it for audit.' }
  $i = 0
  $rows = @(foreach ($item in (Import-Csv -LiteralPath "$inputRoot/inventory.csv" | Sort-Object File)) {
      $paths = Get-SinglePaths $item.File
      $original = [IO.File]::ReadAllText($paths.Original)
      $plan = Get-SingleProposal $original
      if (!$plan) { continue }
      if ((Get-Digest $paths.Original) -cne $item.Sha256) { throw "Frozen source drift: $($item.File)" }
      $live = Get-Digest $paths.Live
      $reason = if ($live -cne $item.Sha256) { 'live differs from frozen source' } else { $plan.Reason }
      $batchId = if (!$reason) { 1 + [int][Math]::Floor($i++ / $BatchSize) }
      [pscustomobject]@{ File = $item.File; Batch = $batchId; Policy = $plan.Kind; Reason = $reason; Before = $item.Sha256; LiveAtPrepare = $live }
    })
  if ($rows.Count -ne 386 -or @($rows.File | Sort-Object -Unique).Count -ne 386) { throw "Expected 386 distinct members, got $($rows.Count)." }
  $null = New-Item -ItemType Directory -Path $evidence -Force
  $rows | Export-Csv -LiteralPath $index
  $rows | Group-Object Batch, Policy, Reason | Select-Object Count, Name
  return
}

$rows = @(Import-Csv -LiteralPath $index)
if ($Phase -eq 'Audit') {
  $verified = @{}
  $batches = [Collections.Generic.List[object]]::new()
  $handoffs = [Collections.Generic.List[object]]::new()
  foreach ($id in @($rows.Batch | Where-Object { $_ } | Sort-Object -Unique)) {
    $name = "$evidence/batch-$('{0:00}' -f [int]$id)"
    $report = Get-Content -Raw -LiteralPath "$name/report.json" | ConvertFrom-Json -AsHashtable
    if ($report.Batch -ne [int]$id -or $report.Inventory -cne (Get-Digest $index)) { throw "Invalid batch report: $id" }
    $batches.Add(@{ Batch = $id; Runtime = $report.Runtime; Policies = $report.Policies; PairedCases = $report.Policies * $report.Cases })
    foreach ($entry in $report.Files) {
      if ($verified.ContainsKey($entry.File)) { throw "Duplicate verification: $($entry.File)" }
      $verified[$entry.File] = $entry
    }
  }
  foreach ($row in $rows) {
    $path = Get-SinglePaths $row.File
    if ((Get-Digest $path.Original) -cne $row.Before) { throw "Frozen source drift: $($row.File)" }
    if ($row.Batch -and (!$verified.ContainsKey($row.File) -or $verified[$row.File].Before -cne $row.Before)) {
      throw "Missing verification: $($row.File)"
    }
    $owner = if (!$row.Batch -and $row.File -like 'Altova.*/*') { 'Franklin' }
    elseif (!$row.Batch -and $row.Reason -eq 'nonterminal or unsupported switch') { 'Kierkegaard' }
    if ($owner) {
      $live = if (Test-Path -LiteralPath $path.Live -PathType Leaf) { Get-Digest $path.Live }
      $handoffs.Add(@{ File = $row.File; Owner = $owner; Live = $live; Drift = $live -cne $row.LiveAtPrepare })
      continue
    }
    $expected = if ($row.Batch) { $verified[$row.File].After } else { $row.LiveAtPrepare }
    if ((Get-Digest $path.Live) -cne $expected) { throw "Live drift: $($row.File)" }
  }
  $retained = $rows.Count - $verified.Count - $handoffs.Count
  @{ Total = $rows.Count; Migrated = $verified.Count; RetainedHere = $retained; Batches = $batches; Handoffs = $handoffs } |
    ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$evidence/audit.json"
  $drift = $handoffs.FindAll({ param($entry) $entry.Drift }).Count
  "Audited $($rows.Count) tasks: $($verified.Count) migrated, $retained unchanged, $($handoffs.Count) handed off ($drift with live drift)."
  return
}

$selected = @($rows.Where({ $_.Batch -eq [string]$Batch }))
if (!$Batch -or !$selected.Count -or $selected.Count -gt 32) { throw 'Select an existing batch of at most 32 tasks.' }
$batchDir = "$evidence/batch-$('{0:00}' -f $Batch)"
$reportPath = "$batchDir/report.json"
$runtime = Get-RuntimeDigest
if ($Phase -eq 'Apply') {
  $report = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json -AsHashtable
  if ($report.Runtime -cne $runtime -or $report.Inventory -cne (Get-Digest $index) -or $report.Files.Count -ne $selected.Count) {
    throw 'Runtime, inventory or verification report changed.'
  }
  $apply = foreach ($row in $selected) {
    $paths = Get-SinglePaths $row.File
    $entry = @($report.Files.Where({ $_.File -ceq $row.File }))
    if ($entry.Count -ne 1 -or $entry[0].Before -cne $row.Before -or
      (Get-Digest $paths.Original) -cne $row.Before -or (Get-Digest $paths.Live) -cne $row.Before -or
      (Get-Digest $paths.Staged) -cne $entry[0].After) {
      throw "Verified sources or staged output changed: $($row.File)"
    }
    $null = Assert-SingleProposal ([IO.File]::ReadAllText($paths.Original)) ([IO.File]::ReadAllText($paths.Staged))
    $paths
  }
  foreach ($path in $apply) { [IO.File]::Copy($path.Staged, $path.Live, $true) }
  "Applied batch $Batch ($($apply.Count) tasks)."
  return
}

if (Test-Path -LiteralPath $batchDir) { throw "Batch evidence already exists: $batchDir" }
$scratch = (New-Item -ItemType Directory -Path "$batchDir/scratch" -Force).FullName
Copy-Item -LiteralPath "$PSScriptRoot/Policy.ps1" -Destination "$scratch/Script.ps1"
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
. "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
. "$PSScriptRoot/Replay.ps1"
Initialize-SingleReplay $scratch
$cases = @(Get-SingleCases)
$policies = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
$files = foreach ($row in $selected) {
  $paths = Get-SinglePaths $row.File
  if ((Get-Digest $paths.Original) -cne $row.Before -or (Get-Digest $paths.Live) -cne $row.Before) { throw "Source drift: $($row.File)" }
  $original = [IO.File]::ReadAllText($paths.Original)
  $plan = Get-SingleProposal $original
  if ($plan.Reason -or !$plan.Proposal) { throw "No qualified proposal: $($row.File)" }
  $null = New-Item -ItemType Directory -Path (Split-Path $paths.Staged) -Force
  [IO.File]::WriteAllText($paths.Staged, $plan.Proposal)
  $null = Assert-SingleProposal $original ([IO.File]::ReadAllText($paths.Staged))
  if (!$policies.ContainsKey($plan.Before)) {
    $policyId = $policies.Count + 1
    $old = [scriptblock]::Create($plan.Before)
    $new = [scriptblock]::Create($plan.After)
    $before = [ordered]@{}
    foreach ($case in $cases) {
      $obs = Invoke-SingleObservation $old $case ($case.Id -in 'rollback', 'unchanged') -Legacy
      Assert-SingleBaseline $obs $case $plan.Kind
      $before[$case.Id] = $obs
    }
    $before | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath "$batchDir/policy-$policyId-before.json"
    $after = [ordered]@{}
    foreach ($case in $cases) {
      $obs = Invoke-SingleObservation $new $case ($case.Id -in 'rollback', 'unchanged')
      Assert-SingleObservation $before[$case.Id] $obs "$($row.File)/$($case.Id)"
      $after[$case.Id] = $obs
    }
    $after | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath "$batchDir/policy-$policyId-after.json"
    $policies[$plan.Before] = $policyId
  }
  @{ File = $row.File; Before = $row.Before; After = Get-Digest $paths.Staged; Policy = $policies[$plan.Before] }
}
if ($runtime -cne (Get-RuntimeDigest)) { throw 'Runtime changed during replay.' }
@{ Batch = $Batch; Inventory = Get-Digest $index; Runtime = $runtime; Files = @($files); Policies = $policies.Count; Cases = $cases.Count } |
  ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath
"Verified batch $Batch ($($files.Count) tasks, $($policies.Count) exact suffixes, $($cases.Count) cases each)."
