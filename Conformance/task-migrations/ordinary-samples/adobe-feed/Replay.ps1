#Requires -Version 7.6
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Compare the direct converter and the Core-bound Adobe candidate against the frozen dry submission.
.PARAMETER Route
  Replay the direct converter, the Core source provider, or both.
.PARAMETER EvidenceDirectory
  A fresh directory for staging and provider output. Required when running only the provider.
#>
[CmdletBinding()]
param (
  [ValidateSet('Direct', 'Provider')][string[]]$Route = @('Direct', 'Provider'),
  [ValidateNotNullOrEmpty()][string]$EvidenceDirectory
)

$ErrorActionPreference = 'Stop'
$samples = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path -LiteralPath "$samples/../../..").Path
if (!$EvidenceDirectory) {
  if ('Direct' -notin $Route) { throw '-EvidenceDirectory is required for -Route Provider.' }
  $EvidenceDirectory = Join-Path $repo "Sandbox/Evidence/task-migrations/adobe-feed/run-$([guid]::NewGuid())"
}
if (Test-Path -LiteralPath $EvidenceDirectory) { throw "Use a fresh evidence directory: $EvidenceDirectory" }

$run = (New-Item -ItemType Directory -Path $EvidenceDirectory).FullName
$name = 'Adobe.WorkfrontProof'
if ('Direct' -in $Route) {
  $candidateRoot = Join-Path $run 'direct-candidates'
  foreach ($sample in Get-ChildItem -LiteralPath "$samples/legacy" -Directory) {
    $target = (New-Item -ItemType Directory -Path (Join-Path $candidateRoot $sample.Name)).FullName
    $taskPath = Join-Path "$repo/Tasks" $sample.Name
    Copy-Item -LiteralPath "$taskPath/Config.yaml" -Destination $target
    $script = if ($sample.Name -ceq $name) { "$PSScriptRoot/Script.ps1" } else { "$taskPath/Script.ps1" }
    Copy-Item -LiteralPath $script -Destination $target
  }
  $stage = & "$repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$run/direct-stage" -Plugin Task.Package, Network.GitHub, Content.Html, Content.Format
  & "$PSHOME/pwsh" -NoProfile -NonInteractive -File "$samples/Replay.ps1" -Phase Compare -CandidateRoot $candidateRoot -StageRoot $stage.FullName
  if ($LASTEXITCODE) { throw 'The existing ordinary-samples replay did not match the frozen oracle.' }
}

if ('Provider' -in $Route) {
  . "$samples/../shared-dry-run/Replay.ps1"
  Import-Module powershell-yaml -ErrorAction Stop
  $stage = & "$repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$run/provider-stage" -Plugin Task.Package, WinGet.Repository.Local, Host.StatusReport, Messaging.Core, Source.Core, Source.ElectronBuilder, Content.ElectronBuilderFeed
  $replay = @{ Repository = $repo; CasePath = $PSScriptRoot; Stage = $stage.FullName; Reference = "$samples/reference"; Plugins = @('Task.Package', 'WinGet.Repository.Local', 'Host.StatusReport', 'Messaging.Core', 'Source.Core', 'Source.ElectronBuilder', 'Content.ElectronBuilderFeed') }
  $hookOwner = Join-Path $replay.Stage 'Plugins/Content.ElectronBuilderFeed'
  Add-DryRunReplayHooks $replay $hookOwner
  $sourceOwner = Join-Path $replay.Stage 'Plugins/Source.ElectronBuilder'
  $hooks = [IO.Directory]::CreateDirectory((Join-Path $sourceOwner 'Hooks')).FullName
  [IO.File]::Copy("$PSScriptRoot/BeforeTask.ps1", "$hooks/BeforeTask.ps1")
  Update-DryRunReplayDescriptor $sourceOwner
  Install-DryRunSourceStartupWrapper -Owner $hookOwner -ProviderId 'Source.ElectronBuilder' -InjectScript "$PSScriptRoot/RunnerStarting.ps1"

  $fixture = (Get-Content -LiteralPath "$samples/sources.json" -Raw | ConvertFrom-Json -AsHashtable)[$name]
  $fixture.task = $name
  $fixture.prior = Get-Content -LiteralPath "$samples/legacy/$name/State.yaml" -Raw | ConvertFrom-Yaml -Ordered
  $fixture.commands = @('ConvertFrom-ElectronBuilderUpdateFeed', 'Join-Uri')
  $project = Join-Path $run 'provider-project'
  $result = (Invoke-DryRunLayout $replay staged $project $fixture -TaskSource $PSScriptRoot).ToJsonString() | ConvertFrom-Json
  $result.state.Version | Should -BeExactly $fixture.version
  ([uri]$result.state.Installer[0].InstallerUrl).AbsoluteUri | Should -BeExactly ([uri]$fixture.url).AbsoluteUri
  $result.io | Should -BeExactly 'Download'
  $result.dryReturns | Should -Be 1

  $frozen = @(Get-ChildItem -LiteralPath "$PSScriptRoot/frozen" -File -Filter '*.yaml' | Sort-Object Name)
  $frozen.Count | Should -Be 4
  $out = Join-Path $project 'Outputs/WinGet'
  $versionPath = Join-Path $name 'offline-pub'
  $files = @(Get-ChildItem -LiteralPath $out -Recurse -File | ForEach-Object { [IO.Path]::GetRelativePath($out, $_.FullName) } | Sort-Object)
  $expected = @($frozen | ForEach-Object { Join-Path $versionPath $_.Name } | Sort-Object)
  ($files -join '|') | Should -BeExactly ($expected -join '|')
  foreach ($file in $frozen) {
    $new = Join-Path (Join-Path $out $versionPath) $file.Name
    [Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes($file.FullName), [IO.File]::ReadAllBytes($new)) |
      Should -BeTrue -Because "$($file.Name) must match the frozen manifest byte for byte"
  }
  Write-Output "Core-bound Adobe provider: $($files.Count) byte-identical dry manifests. Evidence: $project"
}
