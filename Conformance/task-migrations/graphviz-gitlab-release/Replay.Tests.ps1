#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'Graphviz GitLab release migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}
    $handler = Join-Path $PSScriptRoot '../../flat-plugins/Source.GitLabRelease/GitLabReleaseFixtureHandler.cs'

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $modules = Split-Path -Parent $Owner
      $provider = if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') { 'Dumplings.Plugins/Plugins/Source.GitLabRelease' } else { 'Source.GitLabRelease' }
      $startup = Join-Path $modules "$provider/Hooks"
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1", $handler -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh Graphviz evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Content.Html' -Plugin 'Source.GitLabRelease', 'Content.Html', 'Content.Format'
    $name = 'Graphviz.Graphviz'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/latest.json" -Raw
    $changelog = Get-Content -LiteralPath "$PSScriptRoot/changelog.md" -Raw
    $projectId = 4207231
    $version = '16.1.2'
    $assets = @{}
    $packages = "https://gitlab.com/api/v4/projects/$projectId/packages/generic/graphviz-releases"
    $expected = @(
      @{ Architecture = 'x86'; InstallerUrl = "$packages/$version/windows_10_cmake_Release_graphviz-install-$version-win32.exe" }
      @{ Architecture = 'x64'; InstallerUrl = "$packages/$version/windows_10_cmake_Release_graphviz-install-$version-win64.exe" }
    )
    foreach ($entry in $expected) {
      $assets[$entry.InstallerUrl] = "Synthetic Graphviz $($entry.Architecture) installer body"
    }
  }

  It '<Outcome> has frozen state, effects, and manifest parity in checkout and stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '16.1.1'; Emits = $true }
    @{ Outcome = 'Unchanged'; PriorVersion = '16.1.2'; Emits = $false }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $fixture = @{
      task = $name; project = $projectId; source = "https://gitlab.com/api/v4/projects/$projectId/releases/permalink/latest"
      feed = $feed; assets = $assets; changelog = $changelog; changelogUri = 'https://gitlab.com/graphviz/graphviz/-/raw/HEAD/CHANGELOG.md'
      prior    = @{
        Version = $PriorVersion; Locale = @()
        Installer = @(foreach ($entry in $expected) {
            @{ Architecture = $entry.Architecture; InstallerUrl = $entry.InstallerUrl.Replace($version, $PriorVersion) }
          })
      }
      commands = @('ConvertTo-UnescapedUri', 'Convert-MarkdownToHtml', 'Get-TextContent', 'Format-Text')
      provider = $false
    }
    $before = Join-Path $root "$case-before-checkout"
    $legacy = Invoke-DryRunLayout $replay checkout $before $fixture -TaskSource "$PSScriptRoot/baseline"
    $paths = if ($Emits) { '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$name/$version/$name$_.yaml" } }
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
    $observation.state.Installer.InstallerUrl | Should -Be $expected.InstallerUrl
    $observation.dryReturns | Should -Be ([int]$Emits)
    if (!$Emits) {
      $observation.state.ReleaseTime | Should -BeNullOrEmpty
      $observation.state.Locale | Should -BeNullOrEmpty
      $observation.status | Should -BeNullOrEmpty
      $observation.io | Should -BeNullOrEmpty
      return
    }

    $observation.status | Should -Be @('Updated', 'Changed')
    ([datetime]$observation.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-11-21T05:11:33.13Z').ToUniversalTime()
    $observation.io[0] | Should -BeExactly 'changelog'
    @($observation.io | Select-Object -Skip 1 | Sort-Object) | Should -Be @($assets.Keys | Sort-Object)
    $notes = ($observation.state.Locale | Where-Object { $_.Locale -ceq 'en-US' -and $_.Key -ceq 'ReleaseNotes' }).Value
    $notes | Should -Match '\AFixed\s+- Improve the fixture layout\.\z'
    foreach ($path in $paths) {
      $yaml = Get-Content -LiteralPath (Join-Path $before "Outputs/WinGet/$path") -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        $yaml.Installers | Should -HaveCount 2
        ([datetime]$yaml.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-11-21'
        foreach ($architecture in 'x86', 'x64') {
          $installer = @($yaml.Installers | Where-Object Architecture -CEQ $architecture)
          $installer | Should -HaveCount 1
          $url = ($expected | Where-Object Architecture -CEQ $architecture).InstallerUrl
          $installer[0].InstallerUrl | Should -BeExactly $url
          $installer[0].InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($assets[$url]))))
        }
      }
      if ($yaml.ManifestType -eq 'defaultLocale') { $yaml.ReleaseNotes.ReplaceLineEndings("`n") | Should -BeExactly $notes }
    }
  }
}
