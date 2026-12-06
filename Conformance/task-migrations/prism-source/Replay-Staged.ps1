#Requires -Version 7.4
<#
.SYNOPSIS
  Compare frozen and current Prism task behavior using an isolated staged source and offline fixtures.
.PARAMETER StageRoot
  Installed stage containing the GitHub client and release source plugin.
.PARAMETER EvidenceDirectory
  Fresh output directory. Defaults to a new run under Sandbox/Evidence/qyzhg.Prism-staged.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$StageRoot,
  [string]$EvidenceDirectory
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").ProviderPath
$stage = (Resolve-Path -LiteralPath $StageRoot).ProviderPath
foreach ($file in @(
    'Modules/Network.GitHub/Network.GitHub.psm1'
    'Modules/Source.GitHubRelease/Plugin.psd1'
    'Modules/Source.GitHubRelease/Hooks/RunnerStarting.ps1'
    'Modules/Source.GitHubRelease/Validate.ps1'
    'Modules/Source.GitHubRelease/Read.ps1'
    'Modules/Source.GitHubRelease/ReadRelease.ps1'
  )) {
  if (!(Test-Path -LiteralPath (Join-Path $stage $file) -PathType Leaf)) { throw "Missing staged file: $stage/$file" }
}
if (!$EvidenceDirectory) { $EvidenceDirectory = "$root/Sandbox/Evidence/qyzhg.Prism-staged/run-$([guid]::NewGuid())" }
if (Test-Path -LiteralPath $EvidenceDirectory) { throw "Choose a new evidence directory: $EvidenceDirectory" }
$run = (New-Item -ItemType Directory -Path $EvidenceDirectory -Force).FullName
$fixture = Get-Content -LiteralPath "$root/Conformance/task-decisions/ordinary.v1.json" -Raw | ConvertFrom-Json
$fixture.release.body = 'Fixed **offline** replay.'
$releasePath = "$run/release-input.json"
$fixture.release | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $releasePath

& "$PSHOME/pwsh" -NoProfile -NonInteractive -Command {
  param($Capture, $RunDirectory, $StageRoot, $ReleasePath, $Expected)
  $ErrorActionPreference = 'Stop'
  $env:GH_DUMPLINGS_TOKEN = ''
  $config = New-PesterConfiguration
  $config.Run.Container = New-PesterContainer -Path $Capture -Data @{ RunDirectory = $RunDirectory; StageRoot = $StageRoot; ReleasePath = $ReleasePath }
  $config.Run.PassThru = $true
  $config.TestResult.Enabled = $false
  $config.Output.Verbosity = 'Detailed'
  $result = Invoke-Pester -Configuration $config
  if ($result.Result -ne 'Passed' -or $result.PassedCount -ne [int]$Expected) { exit 1 }
} -args "$PSScriptRoot/Capture-Staged.ps1", $run, $stage, $releasePath, (2 * $fixture.cases.Count)
if ($LASTEXITCODE) { throw "Prism capture failed. Evidence: $run" }

$json = [System.Text.Json.Nodes.JsonNode]
$comparedFiles = 0
$indices = @{ Before = [ordered]@{}; Compare = [ordered]@{} }
foreach ($case in $fixture.cases) {
  $id = $case.id
  $oldPath = "$run/Before/$id"
  $newPath = "$run/Compare/$id"
  $before = $json::Parse([IO.File]::ReadAllText("$oldPath/observed.json"))
  $after = $json::Parse([IO.File]::ReadAllText("$newPath/observed.json"))
  if (!$json::DeepEquals($before, $after)) {
    $differences = $before.GetEnumerator() | Where-Object { !$json::DeepEquals($_.Value, $after[$_.Key]) } | ForEach-Object Key
    throw "Prism case ${id} differs in $($differences -join ', '). Evidence: $run"
  }
  foreach ($manifest in $after['manifests'].GetEnumerator()) {
    $relative = $manifest.Key
    if (![Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes("$oldPath/$relative"), [IO.File]::ReadAllBytes("$newPath/$relative"))) {
      throw "Manifest bytes differ: $id/$relative"
    }
    $comparedFiles++
  }
  $indices.Before[$id] = ConvertFrom-Json -InputObject $before.ToJsonString() -AsHashtable
  $indices.Compare[$id] = ConvertFrom-Json -InputObject $after.ToJsonString() -AsHashtable
}
foreach ($phase in 'Before', 'Compare') {
  [ordered]@{ capture = "$run/$phase"; cases = $indices[$phase] } |
    ConvertTo-Json -Depth 80 | Set-Content -LiteralPath "$run/$phase/index.json"
}
[ordered]@{
  before = "$run/Before/index.json"; after = "$run/Compare/index.json"
  cases = $fixture.cases.Count; identicalManifestFiles = $comparedFiles
  compared = @('releaseValuesAndClrTypes', 'candidateAndReleaseTimeType', 'stateAndOrderedEffects', 'manifestPathsHashesAndBytes')
} | ConvertTo-Json | Set-Content -LiteralPath "$run/parity.json"
Write-Output "Verified exact staged Prism parity: $run/parity.json"
