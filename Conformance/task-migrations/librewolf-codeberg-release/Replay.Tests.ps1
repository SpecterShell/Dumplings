#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'LibreWolf Codeberg release migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}
    $handler = Join-Path $PSScriptRoot '../../flat-plugins/Source.CodebergRelease/CodebergReleaseFixtureHandler.cs'

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $startup = $hooks
      if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') {
        $startup = Join-Path (Split-Path -Parent $Owner) 'Dumplings.Plugins/Plugins/Source.CodebergRelease/Hooks'
      }
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1", $handler -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh LibreWolf evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Source.CodebergRelease' -Plugin 'Source.CodebergRelease'
    $name = 'LibreWolf.LibreWolf'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/latest.json" -Raw
    $version = '161.0.1-1'
    $releasePage = "https://codeberg.org/librewolf/bsys6/releases/tag/$version"
    $mirror = "https://dl.librewolf.net/librewolf/$version"
    $assets = @{}
    $expected = @(
      @{ Architecture = 'x64'; InstallerUrl = "$mirror/librewolf-$version-windows-x86_64-setup.exe" }
      @{ Architecture = 'arm64'; InstallerUrl = "$mirror/librewolf-$version-windows-arm64-setup.exe" }
    )
    foreach ($entry in $expected) {
      $assets[$entry.InstallerUrl] = "Synthetic LibreWolf $($entry.Architecture) installer body"
    }
  }

  It '<Outcome> has frozen state, effects, and manifest parity in checkout and stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '161.0-1'; Flags = @('Updated', 'Changed') }
    @{ Outcome = 'Changed'; PriorVersion = '161.0.1-1'; Flags = @('Changed') }
    @{ Outcome = 'Unchanged'; PriorVersion = '161.0.1-1'; Flags = @() }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $emits = $Outcome -ceq 'Updated'
    $fixture = @{
      task = $name; repository = 'librewolf/bsys6'; source = 'https://codeberg.org/api/v1/repos/librewolf/bsys6/releases/latest'
      feed = $feed; assets = $assets
      prior    = @{
        Version = $PriorVersion; Locale = @()
        Installer = @(foreach ($entry in $expected) {
            $previous = $entry.InstallerUrl.Replace($version, $PriorVersion)
            if ($Outcome -ceq 'Changed' -and $entry.Architecture -ceq 'x64') { $previous = $previous.Replace('-setup.exe', '-previous-setup.exe') }
            @{ Architecture = $entry.Architecture; InstallerType = 'nullsoft'; InstallerUrl = $previous }
          })
      }
      commands = @('ConvertTo-UnescapedUri')
      provider = $false
    }
    $before = Join-Path $root "$case-before-checkout"
    $legacy = Invoke-DryRunLayout $replay checkout $before $fixture -TaskSource "$PSScriptRoot/baseline"
    $paths = if ($emits) { '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$name/$version/$name$_.yaml" } }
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
    $observation.state.Installer.Architecture | Should -Be $expected.Architecture
    $observation.state.Installer.InstallerType | Should -Be @('nullsoft', 'nullsoft')
    $observation.state.Installer.InstallerUrl | Should -Be $expected.InstallerUrl
    $observation.dryReturns | Should -Be ([int]$emits)
    @($observation.status) | Should -Be $Flags
    if ($Outcome -ceq 'Unchanged') {
      $observation.state.ReleaseTime | Should -BeNullOrEmpty
      $observation.state.Locale | Should -BeNullOrEmpty
    } else {
      ([datetime]$observation.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-12-02T20:47:52Z').ToUniversalTime()
      ($observation.state.Locale | Where-Object { $_.Locale -ceq 'en-US' -and $_.Key -ceq 'ReleaseNotesUrl' }).Value | Should -BeExactly $releasePage
    }
    if (!$emits) {
      $observation.io | Should -BeNullOrEmpty
      return
    }

    @($observation.io | Sort-Object) | Should -Be @($assets.Keys | Sort-Object)
    foreach ($path in $paths) {
      $yaml = Get-Content -LiteralPath (Join-Path $before "Outputs/WinGet/$path") -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        $yaml.Installers | Should -HaveCount 2
        ([datetime]$yaml.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-12-02'
        foreach ($architecture in 'x64', 'arm64') {
          $installer = @($yaml.Installers | Where-Object Architecture -CEQ $architecture)
          $installer | Should -HaveCount 1
          $url = ($expected | Where-Object Architecture -CEQ $architecture).InstallerUrl
          $installer[0].InstallerUrl | Should -BeExactly $url
          ($installer[0].InstallerType ?? $yaml.InstallerType) | Should -BeExactly 'nullsoft'
          $installer[0].InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($assets[$url]))))
        }
      }
      if ($yaml.ManifestType -eq 'defaultLocale') { $yaml.ReleaseNotesUrl | Should -BeExactly $releasePage }
    }
  }
}
