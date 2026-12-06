#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'Unity Hub electron-builder migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $modules = Split-Path -Parent $Owner
      $provider = if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') { 'Dumplings.Plugins/Plugins/Source.ElectronBuilder' } else { 'Source.ElectronBuilder' }
      $startup = Join-Path $modules "$provider/Hooks"
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1" -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh Unity Hub evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Content.ElectronBuilderFeed' -Plugin 'Source.ElectronBuilder'
    $name = 'Unity.UnityHub'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/latest.yml" -Raw
    $urlRoot = 'https://public-cdn.cloud.unity3d.com/hub/prod/'
    $version = '4.0.2'
    $manifestVersion = '4.0.2.65535'
    $expected = @(
      @{ Architecture = 'x64'; InstallerType = 'nullsoft'; InstallerUrl = "${urlRoot}4.0.2/UnityHubSetup-4.0.2-x64-msix-converter.exe" }
      @{ Architecture = 'arm64'; InstallerType = 'nullsoft'; InstallerUrl = "${urlRoot}4.0.2/UnityHubSetup-4.0.2-arm64-msix-converter.exe" }
      @{ Architecture = 'x64'; InstallerType = 'msix'; InstallerUrl = "${urlRoot}4.0.2/UnityHubSetup-4.0.2-x64.msix" }
      @{ Architecture = 'arm64'; InstallerType = 'msix'; InstallerUrl = "${urlRoot}4.0.2/UnityHubSetup-4.0.2-arm64.msix" }
    )
    $assets = @{}
    foreach ($entry in $expected) {
      $assets[$entry.InstallerUrl] = "Synthetic Unity Hub $($entry.Architecture) $($entry.InstallerType) installer body"
    }
  }

  It '<Outcome> has frozen state, effects, and manifest parity in checkout and stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '4.0.1'; Emits = $true }
    @{ Outcome = 'Unchanged'; PriorVersion = '4.0.2'; Emits = $false }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $fixture = @{
      task     = $name
      source   = "${urlRoot}latest.yml"
      feed     = $feed
      assets   = $assets
      prior    = @{
        Version = $PriorVersion; RealVersion = "$PriorVersion.65535"; Locale = @()
        Installer = @(foreach ($entry in $expected) {
            @{ Architecture = $entry.Architecture; InstallerType = $entry.InstallerType; InstallerUrl = $entry.InstallerUrl.Replace($version, $PriorVersion) }
          })
      }
      commands = @('Join-Uri')
      provider = $false
    }
    $before = Join-Path $root "$case-before-checkout"
    $legacy = Invoke-DryRunLayout $replay checkout $before $fixture -TaskSource "$PSScriptRoot/baseline"
    $paths = if ($Emits) { '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$name/$manifestVersion/$name$_.yaml" } }
    $fixture.provider = $true
    foreach ($layout in 'checkout', 'staged') {
      $after = Join-Path $root "$case-after-$layout"
      $result = Invoke-DryRunLayout $replay $layout $after $fixture
      [Text.Json.Nodes.JsonNode]::DeepEquals($legacy, $result) | Should -BeTrue -Because "$case $layout should match: $legacy vs $result"
      Assert-DryRunManifestParity @{ Checkout = $before; Staged = $after } $paths
    }

    $observation = $legacy.ToJsonString() | ConvertFrom-Json
    $observation.outcome | Should -BeExactly $Outcome
    $observation.accepted | Should -BeTrue
    $observation.state.Version | Should -BeExactly $version
    $observation.state.RealVersion | Should -BeExactly $manifestVersion
    $observation.state.Installer.Architecture | Should -Be $expected.Architecture
    $observation.state.Installer.InstallerType | Should -Be $expected.InstallerType
    $observation.state.Installer.InstallerUrl | Should -Be $expected.InstallerUrl
    $observation.dryReturns | Should -Be ([int]$Emits)
    if (!$Emits) {
      $observation.state.ReleaseTime | Should -BeNullOrEmpty
      $observation.status | Should -BeNullOrEmpty
      $observation.io | Should -BeNullOrEmpty
      return
    }

    $observation.status | Should -Be @('Updated', 'Changed')
    ([datetime]$observation.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-11-24T18:45:48.079Z').ToUniversalTime()
    @($observation.io | Sort-Object) | Should -Be @($assets.Keys | Sort-Object)
    foreach ($path in $paths) {
      $yaml = Get-Content -LiteralPath (Join-Path $before "Outputs/WinGet/$path") -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $manifestVersion
      if ($yaml.ManifestType -ne 'installer') { continue }
      $yaml.Installers | Should -HaveCount 4
      ([datetime]$yaml.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-11-24'
      foreach ($installer in $yaml.Installers) {
        $architecture = $installer.Architecture
        $type = $installer.InstallerType
        $match = @($expected | Where-Object { $_.Architecture -ceq $architecture -and $_.InstallerType -ceq $type })
        $match | Should -HaveCount 1
        $url = $match[0].InstallerUrl
        $installer.InstallerUrl | Should -BeExactly $url
        $installer.InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($assets[$url]))))
      }
      @($yaml.Installers.InstallerUrl | Sort-Object) | Should -Be @($assets.Keys | Sort-Object)
    }
  }
}
