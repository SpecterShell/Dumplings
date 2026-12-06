#Requires -Version 7.4
[CmdletBinding()]
param([switch]$ReplayOnly)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
. "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
. "$PSScriptRoot/Replay.ps1"
$evidence = if ($ReplayOnly) { [IO.Directory]::CreateTempSubdirectory('dumplings-custom-fallback-').FullName }
else { "$root/Sandbox/Evidence/custom-fallback" }
$null = New-Item -ItemType Directory -Path "$evidence/scratch" -Force
Copy-Item -LiteralPath "$PSScriptRoot/Replay.ps1" -Destination "$evidence/scratch/Script.ps1"
Initialize-SingleReplay "$evidence/scratch"
$names = 'Adobe.CreativeCloud', 'Autodesk.Fusion', 'CitroLabs.EgoLite', 'Corsair.iCUE.5', 'DeepL.DeepL', 'ItchIo.Itch', 'NordSecurity.NordLayerBrowser', 'Xink.XinkClientAD'
$qualified = 'Adobe.CreativeCloud', 'CitroLabs.EgoLite', 'Corsair.iCUE.5', 'Xink.XinkClientAD'
if ($ReplayOnly) { $names = $qualified }
$inventory = Import-Csv "$root/Sandbox/Evidence/custom-branch-review/inventory.csv"
$cases = @(Get-FallbackCases)
$groups = @{}
$rows = foreach ($name in $names) {
  $file = "$name/Script.ps1"
  $entry = @($inventory.Where({ $_.File -ceq $file }))
  $frozen = "$root/Sandbox/Evidence/custom-branch-review/before/$file"
  $live = "$root/Tasks/$file"
  if ($entry.Count -ne 1 -or
    (Get-FileHash $frozen).Hash -cne $entry[0].Sha256) { throw "Frozen inventory mismatch: $name" }
  $source = [IO.File]::ReadAllText($frozen)
  if ($name -notin $qualified) {
    if ([IO.File]::ReadAllText($live) -cne $source) { throw "Skipped source changed: $name" }
    @{ File = $file; Result = 'Skipped'; Reason = 'Source-specific metadata callback lacks fixture'; Before = $entry[0].Sha256 }
    continue
  }
  $plan = Get-FallbackProposal $source
  $reader = ''
  $tracked = $name -in 'CitroLabs.EgoLite', 'Corsair.iCUE.5'
  if ($tracked) {
    $tokens = $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$errors)
    $reader = $ast.EndBlock.Statements[0].Extent.Text
    if ($reader -notlike 'function Read-Installer*') { throw 'Unexpected reader.' }
  }
  $key = $reader + $plan.Before
  if (!$groups.ContainsKey($key)) {
    $id = $groups.Count + 1
    $before = [ordered]@{}
    $after = [ordered]@{}
    foreach ($case in $cases) {
      if (!$tracked -and $case.Id -in 'download-error', 'hash-error') { continue }
      $before[$case.Id] = Invoke-FallbackObservation $plan.Before $case $reader -Legacy
      Assert-FallbackBaseline $before[$case.Id] $case $tracked
      $after[$case.Id] = Invoke-FallbackObservation $plan.After $case $reader
      Assert-SingleObservation $before[$case.Id] $after[$case.Id] "$name/$($case.Id)"
    }
    $mutations = [ordered]@{
      DroppedReturns       = @{ Code = $plan.After -creplace '(?m)^\s*return\s*$', ''; Case = 'rollback' }
      NoFollowLog          = @{ Code = $plan.After.Replace(' -FollowLog', ''); Case = 'rollback' }
      NoRecordCheck        = @{ Code = $plan.After.Replace(' -RecordCheck', ''); Case = 'rollback' }
      MissingIgnorePRCheck = @{ Code = $plan.After.Replace('$this.Config.IgnorePRCheck = $true', ''); Case = 'changed-hash' }
      InvertedHash         = @{ Code = $plan.After.Replace('InstallerSha256 -eq', 'InstallerSha256 -ne'); Case = 'changed-hash' }
    }
    if ($tracked) {
      $mutations.DroppedETagHistory = @{ Code = $plan.After.Replace('$this.LastState.ETag + $ETag', '@($ETag)'); Case = 'changed-tag-same-hash' }
    }
    foreach ($mutation in $mutations.Keys) {
      $test = $mutations[$mutation]
      if ($test.Code -ceq $plan.After) { throw "Mutation did not change source: $mutation" }
      $case = $cases.Where({ $_.Id -ceq $test.Case })[0]
      $observed = Invoke-FallbackObservation $test.Code $case $reader
      $rejected = $false
      try { Assert-SingleObservation $before[$case.Id] $observed $mutation } catch { $rejected = $true }
      if (!$rejected) { throw "Replay missed mutation: $mutation" }
    }
    $before | ConvertTo-Json -Depth 40 | Set-Content "$evidence/group-$id-before.json"
    $after | ConvertTo-Json -Depth 40 | Set-Content "$evidence/group-$id-after.json"
    @($mutations.Keys) | ConvertTo-Json | Set-Content "$evidence/group-$id-mutations.json"
    $groups[$key] = $id
  }
  $row = @{ File = $file; Result = 'Verified'; Group = $groups[$key]; Before = $entry[0].Sha256 }
  if (!$ReplayOnly) {
    $actual = [IO.File]::ReadAllText($live)
    if ($actual -cne $source -and $actual -cne $plan.Proposal) { throw "Live source drift: $name" }
    $row.After = (Get-FileHash $live).Hash
    $row.Applied = $actual -ceq $plan.Proposal
  }
  $row
}
$runtimeFiles = @((Get-Module -All | Where-Object Path -Like "$root/Modules/Dumplings.Plugins/*").Path)
$runtimeFiles += @(Get-ChildItem "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels" -File -Filter '*.ps1' | Select-Object -ExpandProperty FullName)
$runtimeFiles += "$PSScriptRoot/Replay.ps1", "$PSScriptRoot/Verify.ps1", "$PSScriptRoot/../custom-single/Replay.ps1", "$PSScriptRoot/../custom/NativeReplay.ps1"
$runtime = @($runtimeFiles | Sort-Object -Unique | ForEach-Object { @{ File = $_; Sha256 = (Get-FileHash $_).Hash } })
@{ Files = @($rows); Runtime = $runtime; Groups = $groups.Count; Cases = @(14, 16); MutationsRejected = 11; Scope = 'Post-discovery lifecycle; synthetic download/hash boundaries; recorded dry effects, not manifest generation' } |
  ConvertTo-Json -Depth 8 | Set-Content "$evidence/report.json"
if ($ReplayOnly) { "Replayed $($qualified.Count) frozen tasks in $($groups.Count) groups. Evidence: $evidence" }
else { "Verified $($qualified.Count) tasks in $($groups.Count) groups; skipped 4 source-specific tasks." }
