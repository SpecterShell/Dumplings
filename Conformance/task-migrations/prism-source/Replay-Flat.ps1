#Requires -Version 7.6
<#
.SYNOPSIS
  Run frozen and provider Prism through Core using only a flat plugin installation.
.PARAMETER StageRoot
  An assembled stage for Task.Package, Source.GitHubRelease, Content.Html and Content.Format.
.PARAMETER Case
  An optional subset of the frozen decision fixture IDs. Defaults to all cases.
.PARAMETER EvidenceDirectory
  New directory for the private instrumented stage and disposable Core projects.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$StageRoot,
  [string[]]$Case,
  [string]$EvidenceDirectory
)

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -ErrorAction Stop
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
$sourceStage = (Resolve-Path -LiteralPath $StageRoot).ProviderPath
$stagedPlugins = @(Get-ChildItem -LiteralPath (Join-Path $sourceStage 'Plugins') -Directory | ForEach-Object Name)
foreach ($id in 'Task.Package', 'Source.GitHubRelease', 'Network.GitHub', 'Content.Html', 'Content.Format') {
  if ($id -notin $stagedPlugins) { throw "The flat Prism replay requires $id in the assembled stage." }
}
if ('PackageModule' -in $stagedPlugins -or (Test-Path -LiteralPath (Join-Path $sourceStage 'Modules/PackageModule')) -or (Test-Path -LiteralPath (Join-Path $sourceStage 'Plugins/PackageModule'))) {
  throw 'The flat Prism replay cannot use a stage containing the PackageModule umbrella.'
}
$fixture = Get-Content -LiteralPath "$PSScriptRoot/../../task-decisions/ordinary.v1.json" -Raw | ConvertFrom-Json -AsHashtable
$cases = if ($Case) {
  foreach ($id in $Case) {
    $match = @($fixture.cases | Where-Object id -CEQ $id)
    if ($match.Count -ne 1) { throw "Unknown frozen Prism case: $id" }
    $match[0]
  }
} else { $fixture.cases }
if (@($cases.id | Sort-Object -Unique).Count -ne @($cases).Count) { throw 'Prism case IDs must be unique.' }
if (!$EvidenceDirectory) { $EvidenceDirectory = "$repo/Sandbox/Evidence/qyzhg.Prism-flat/run-$([guid]::NewGuid())" }
$evidencePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EvidenceDirectory)
if ((Test-Path -LiteralPath $evidencePath) -or $evidencePath.StartsWith([IO.Path]::TrimEndingDirectorySeparator($sourceStage) + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
  throw "Choose a fresh evidence directory outside the input stage: $evidencePath"
}
$run = (New-Item -ItemType Directory -Path $evidencePath -Force).FullName
$stage = Join-Path $run 'stage'
Copy-Item -LiteralPath $sourceStage -Destination $stage -Recurse

# Attach only to unused hook slots in the private stage copy.
$contentHtmlDir = Join-Path $stage 'Plugins/Content.Html'
$hookDir = Join-Path $contentHtmlDir 'Hooks'
$null = New-Item -ItemType Directory -Path $hookDir -Force
foreach ($hook in 'WorkerStarting.ps1', 'AfterTask.ps1') {
  if (Test-Path -LiteralPath (Join-Path $hookDir $hook)) { throw "The installed Content.Html already supplies $hook." }
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Flat' $hook) -Destination $hookDir
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ReleaseObservation.ps1') -Destination $hookDir
$contentHtmlDescriptor = Join-Path $contentHtmlDir 'Plugin.psd1'
$descriptorText = [IO.File]::ReadAllText($contentHtmlDescriptor)
if ($descriptorText -notmatch '(?m)^\s*Runtime\s*=') {
  $descriptorText = [regex]::Replace($descriptorText, '\r?\n\}\s*$', "`r`n  Runtime           = 'Runtime.ps1'`r`n}`r`n")
  [IO.File]::WriteAllText($contentHtmlDescriptor, $descriptorText)
}
[IO.File]::WriteAllText((Join-Path $contentHtmlDir 'Runtime.ps1'), (@'
#Requires -Version 7.6
$HookDir = Join-Path $PSScriptRoot 'Hooks'
@{
  Provides = @('winget.repository.write')
  Apply = {
    param($Context, $Config)
    $Dir = $HookDir
    $Desc = @{ Kind = 'GitHub'; Owner = 'offline'; Repository = 'winget-pkgs'; RepositoryId = 1; ManifestPath = 'manifests' }
    $Writer = [pscustomobject]@{}
    $Writer | Add-Member -MemberType ScriptMethod -Name GetDescriptor -Value { $Desc.Clone() }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value { $Desc.Clone() }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetHead -Value { param($Ref) @{ Sha = '1' * 40; TreeSha = '2' * 40 } } -Force
    $Context.Provide('winget.repository.write', $Writer)
    $Context.On('worker:starting', { param($EventContext) & (Join-Path $Dir 'WorkerStarting.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('task:after', { param($EventContext) & (Join-Path $Dir 'AfterTask.ps1') -Context $EventContext }.GetNewClosure())
  }.GetNewClosure()
}
'@ -replace "`r?`n", "`r`n") + "`r`n")
Copy-Item -LiteralPath "$PSScriptRoot/../reference" -Destination (Join-Path $run 'reference') -Recurse
foreach ($variant in 'Frozen', 'Provider') {
  $source = if ($variant -eq 'Frozen') { "$PSScriptRoot/baseline" } else { "$repo/Tasks/qyzhg.Prism" }
  $scripts = (New-Item -ItemType Directory -Path (Join-Path $run 'scripts' $variant) -Force).FullName
  Copy-Item -LiteralPath "$source/Script.ps1", "$source/Config.yaml" -Destination $scripts
}
$fixture.release.body = 'Fixed **offline** replay.'
$fixture.release | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $run 'release-input.json')
$plan = Join-Path $run 'cases.json'
ConvertTo-Json -InputObject @($cases) -Depth 15 | Set-Content -LiteralPath $plan

foreach ($mode in @{ Name = 'serial'; Workers = 1 }, @{ Name = 'thread-job'; Workers = 2 }) {
  $modeRoot = Join-Path $run $mode.Name
  & "$PSHOME/pwsh" -NoProfile -NonInteractive -File "$PSScriptRoot/Flat/Invoke-Mode.ps1" -Repository $repo -Stage $stage -ModeRoot $modeRoot -Plan $plan -Workers $mode.Workers
  if ($LASTEXITCODE) { throw "Flat Prism $($mode.Name) capture failed. Evidence: $run" }
}

$json = [Text.Json.Nodes.JsonNode]
$installerHashes = @{}
foreach ($uri in $fixture.release.assets.browser_download_url) {
  $installerHashes[$uri] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("fixture:$uri")))
}
$manifestCount = 0
foreach ($item in $cases) {
  $baselinePath = Join-Path $run 'serial' $item.id 'Frozen'
  $baseline = $json::Parse([IO.File]::ReadAllText((Join-Path $baselinePath 'observed.json')))
  foreach ($mode in 'serial', 'thread-job') {
    foreach ($variant in 'Frozen', 'Provider') {
      $project = Join-Path $run $mode $item.id $variant
      $file = Join-Path $project 'observed.json'
      $actual = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
      $expect = $item.expected
      $submit = [int]('Submit' -in $expect.effects)
      if (($actual.status -join '|') -cne $expect.status -or $actual.candidate.Version -cne '2.0' -or
        @($actual.events -ceq 'Release').Count -ne 1 -or @($actual.events -ceq 'DryReturn').Count -ne $submit -or
        @($actual.events -ceq 'Submit').Count -ne $submit -or $actual.manifests.Count -ne ($submit * 4) -or
        @($actual.events -ceq 'Write').Count -ne 0 -or $actual.shouldWrite -ne ('Write' -in $expect.effects) -or
        $actual.signatures.Count -ne ($submit * $installerHashes.Count) -or
        $actual.printed.Count -ne [int]('Print' -in $expect.effects) -or
        ($actual.messages.Count -gt 0) -ne ('Message' -in $expect.effects) -or
        $null -ne $actual.logOnDisk) { throw "Frozen case contract mismatch: $file" }
      if ($expect.enriched) {
        if ($actual.candidateReleaseTimeType -cne 'System.DateTime' -or $actual.candidateReleaseTimeKind -cne 'Utc' -or
          $actual.candidate.ReleaseTime.ToUniversalTime().ToString('o') -cne '2026-01-15T12:00:00.0000000Z' -or
          $actual.candidate.Locale[0].Value -cne 'Fixed offline replay.') { throw "Prism enrichment mismatch: $file" }
      } elseif ($actual.candidate.Contains('ReleaseTime')) { throw "Unexpected enrichment: $file" }
      if ($submit) {
        $installerFile = Join-Path $project 'Outputs/WinGet/qyzhg.Prism/offline-pub/qyzhg.Prism.installer.yaml'
        $installerManifest = Get-Content -LiteralPath $installerFile -Raw | ConvertFrom-Yaml -Ordered
        if ($installerManifest.Installers.Count -ne $installerHashes.Count -or
          @($installerManifest.Installers.InstallerUrl | Sort-Object -Unique).Count -ne $installerHashes.Count) {
          throw "Installer entries do not match the fixture: $installerFile"
        }
        foreach ($entry in $installerManifest.Installers) {
          if (!$installerHashes.ContainsKey($entry.InstallerUrl) -or $entry.InstallerSha256 -cne $installerHashes[$entry.InstallerUrl]) {
            throw "Installer hash does not match fixture bytes for $($entry.InstallerUrl): $installerFile"
          }
        }
      }

      $current = $json::Parse([IO.File]::ReadAllText($file))
      if (!$json::DeepEquals($baseline, $current)) {
        $differences = $baseline.GetEnumerator() | Where-Object { !$json::DeepEquals($_.Value, $current[$_.Key]) } | ForEach-Object Key
        throw "Frozen parity mismatch in $($differences -join ', '): $file"
      }
      if ($project -eq $baselinePath) { continue }
      foreach ($relative in $actual.manifests.Keys) {
        $old = [IO.File]::ReadAllBytes((Join-Path $baselinePath 'Outputs' $relative))
        $new = [IO.File]::ReadAllBytes((Join-Path $project 'Outputs' $relative))
        if (![Linq.Enumerable]::SequenceEqual[byte]($old, $new)) { throw "Manifest bytes differ: $project/$relative" }
        $manifestCount++
      }
    }
  }
}
[ordered]@{
  cases = @($cases.id); modes = @('serial', 'thread-job'); identicalManifestFiles = $manifestCount
  stageLayoutSha256    = (Get-FileHash -LiteralPath (Join-Path $stage 'Import-Plugins.ps1')).Hash
  frozenScriptSha256   = (Get-FileHash -LiteralPath (Join-Path $run 'scripts/Frozen/Script.ps1')).Hash
  providerScriptSha256 = (Get-FileHash -LiteralPath (Join-Path $run 'scripts/Provider/Script.ps1')).Hash
} |
  ConvertTo-Json | Set-Content -LiteralPath (Join-Path $run 'parity.json')
Write-Output "Verified full flat Prism parity in serial and thread jobs: $run/parity.json"
