#Requires -Version 7.4
# Run in a fresh process, not in the runner's session.
param([string]$OutputRoot = [IO.Path]::GetTempPath())

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$PSScriptRoot/Policy.ps1"
. "$PSScriptRoot/Replay.ps1"
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
. "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
$dir = (New-Item -ItemType Directory -Path (Join-Path $OutputRoot "dumplings-custom-single-test-$([guid]::NewGuid())") -Force).FullName
Copy-Item -LiteralPath "$PSScriptRoot/Policy.ps1" -Destination "$dir/Script.ps1"
Initialize-SingleReplay $dir
$plainSource = @'
switch -Regex ($this.Check()) {
  # Case 1: Version changed
  'Updated|Rollbacked' {
    $this.Print()
    $this.Write()
    $this.Message()
    $this.Submit()
  }
  # Case 2: Version stayed the same
  default {
    $this.Log('The hash has changed, but the version is not', 'Info')
    $this.Config.IgnorePRCheck = $true
    $this.Print()
    $this.Write()
    $this.Message()
    $this.Submit()
  }
}
'@
$raw = @'
switch -Regex ($this.Check()) {
  # Case 1: Version changed
  'Updated|Rollbacked' {
    $this.Print()
    $this.Write()
    $this.CurrentState.Installer | ForEach-Object -Process { $_.InstallerUrl += "?t=$(Get-Date -Format 'yyyyMMdd')" }
    $this.Message()
    $this.Submit()
  }
  # Case 2: Version stayed the same
  default {
    $this.Log('The hash has changed, but the version is not', 'Info')
    $this.Config.IgnorePRCheck = $true
    $this.Print()
    $this.Write()
    $this.CurrentState.Installer | ForEach-Object -Process { $_.InstallerUrl += "?t=$(Get-Date -Format 'yyyyMMdd')" }
    $this.Message()
    $this.Submit()
  }
}
'@
$plan = Get-SingleProposal $raw
$null = Assert-SingleProposal $raw $plan.Proposal
$cases = @(Get-SingleCases)
$plain = Get-SingleProposal $plainSource
$null = Assert-SingleProposal $plainSource $plain.Proposal
if ($plain.After -notlike '*-notmatch*' -or [regex]::Matches($plain.After, 'Submit-DumplingsTaskManifest').Count -ne 1) {
  throw 'Plain fixture did not exercise the consolidated branches.'
}
foreach ($fixture in $plan, $plain) {
  foreach ($case in $cases) {
    $legacy = Invoke-SingleObservation ([scriptblock]::Create($fixture.Before)) $case $true -Legacy
    Assert-SingleBaseline $legacy $case $fixture.Kind
    $actual = Invoke-SingleObservation ([scriptblock]::Create($fixture.After)) $case $true
    Assert-SingleObservation $legacy $actual $case.Id
  }
}
$rollback = $cases.Where({ $_.Id -eq 'rollback' })[0]
$disabled = $cases.Where({ $_.Id -eq 'rollback-disabled' })[0]
$baseline = Invoke-SingleObservation ([scriptblock]::Create($plan.Before)) $rollback $false -Legacy
$offBaseline = Invoke-SingleObservation ([scriptblock]::Create($plan.Before)) $disabled $false -Legacy
$mutants = [ordered]@{
  RollbackToDefault  = $plan.After.Replace('Updated|Rollbacked', 'Updated')
  NoFollowLog        = $plan.After.Replace(' -FollowLog', '')
  DroppedSubmit      = $plan.After.Replace('Submit-DumplingsTaskManifest -Context $this', '')
  NoRecordCheck      = $plan.After.Replace(' -RecordCheck', '')
  MissingCacheBust   = $plan.After -creplace '(?m)^.*ForEach-Object -Process.*$', ''
  WrongWriteSnapshot = $plan.After -creplace '(?m)^([ ]*Write-DumplingsTaskState -Context \$this)(\r?\n)([ ]*\$this\.CurrentState\.Installer[^\r\n]+)', '$3$2$1'
  EarlyReturn        = $plan.After.Replace('Submit-DumplingsTaskManifest -Context $this', 'return')
}
$results = foreach ($name in $mutants.Keys) {
  $mutant = $mutants[$name]
  if ($mutant -ceq $plan.After) { throw "Mutation did not change code: $name" }
  $code = [scriptblock]::Create($mutant)
  $actual = Invoke-SingleObservation $code $rollback $false
  $rejected = $false
  try { Assert-SingleObservation $baseline $actual $name } catch { $rejected = $true }
  if (!$rejected) { throw "Replay missed $name" }
  $full = $plan.Proposal.Replace($plan.After, $mutant)
  $rejected = $false
  try { $null = Assert-SingleProposal $raw $full } catch { $rejected = $true }
  if (!$rejected) { throw "Structural guard missed $name" }
  $name
}
$actual = Invoke-SingleObservation ([scriptblock]::Create($mutants.NoFollowLog)) $disabled $false
if (!$offBaseline.FollowLog -or $actual.FollowLog) { throw 'Disabled transport did not exercise FollowLog.' }
foreach ($bad in @(
    ($raw + [Environment]::NewLine + 'return')
    $raw.Replace('$this.Print()', 'return')
    ('$this.Status.Clear()' + [Environment]::NewLine + $raw)
    ('$this.Message()' + [Environment]::NewLine + $raw)
  )) {
  if (!(Get-SingleProposal $bad).Reason) { throw 'Unsafe legacy source was accepted.' }
}
@{ Cases = 2 * $cases.Count; MutationsRejected = @($results); UnsafeShapesRejected = 4 } |
  ConvertTo-Json | Set-Content -LiteralPath "$dir/results.json"
"Passed $(2 * $cases.Count) paired cases, $($results.Count) runtime and structural mutations, and 4 unsafe source checks. Evidence: $dir"
