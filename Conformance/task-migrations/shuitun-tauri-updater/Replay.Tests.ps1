#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'Shuitun Tauri updater migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}
    $handler = Join-Path $PSScriptRoot '../../flat-plugins/Source.TauriUpdater/TauriUpdaterFixtureHandler.cs'

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $modules = Split-Path -Parent $Owner
      $provider = if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') { 'Dumplings.Plugins/Plugins/Source.TauriUpdater' } else { 'Source.TauriUpdater' }
      $startup = Join-Path $modules "$provider/Hooks"
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1", $handler -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh Shuitun evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Content.Html' -Plugin 'Source.TauriUpdater', 'Content.Html', 'Content.Format'
    $name = 'Kapibala.Shuitun'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/latest.json" -Raw
    $version = '2.5.4'
    $url = 'https://releases.shuitunapp.com/2.x/v2.5.4/shuitunapp.exe'
    $body = 'Synthetic Shuitun x64 NSIS installer bytes'
  }

  It '<Outcome> has frozen state, effects, and manifest parity in checkout and stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '2.5.1'; Emits = $true }
    @{ Outcome = 'Unchanged'; PriorVersion = '2.5.4'; Emits = $false }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $fixture = @{
      task = $name; source = 'https://releases.shuitunapp.com/latest.json'; feed = $feed; url = $url; body = $body
      prior    = @{ Version = $PriorVersion; Installer = @(@{ InstallerUrl = $url.Replace($version, $PriorVersion) }); Locale = @() }
      commands = @('Convert-MarkdownToHtml', 'Get-TextContent', 'Format-Text')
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
    $observation.state.Installer | Should -HaveCount 1
    $observation.state.Installer[0].InstallerUrl | Should -BeExactly $url
    $observation.dryReturns | Should -Be ([int]$Emits)
    if (!$Emits) {
      $observation.state.ReleaseTime | Should -BeNullOrEmpty
      $observation.state.Locale | Should -BeNullOrEmpty
      $observation.status | Should -BeNullOrEmpty
      $observation.io | Should -BeNullOrEmpty
      return
    }

    $observation.status | Should -Be @('Updated', 'Changed')
    ([datetime]$observation.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-12-02T10:20:57Z').ToUniversalTime()
    $observation.io | Should -Be @($url)
    $notes = ($observation.state.Locale | Where-Object { $_.Locale -ceq 'zh-CN' -and $_.Key -ceq 'ReleaseNotes' }).Value
    $notes | Should -Match '(?s)\AImproved toolbar shortcuts\.\s+Fixed a drawing issue\.\z'
    foreach ($path in $paths) {
      $yaml = Get-Content -LiteralPath (Join-Path $before "Outputs/WinGet/$path") -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        $yaml.Installers | Should -HaveCount 1
        $entry = $yaml.Installers[0]
        ($entry.Architecture ?? $yaml.Architecture) | Should -BeExactly 'x64'
        ($entry.InstallerType ?? $yaml.InstallerType) | Should -BeExactly 'nullsoft'
        ($entry.InstallerUrl ?? $yaml.InstallerUrl) | Should -BeExactly $url
        ($entry.InstallerSha256 ?? $yaml.InstallerSha256) | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
        ([datetime]($entry.ReleaseDate ?? $yaml.ReleaseDate)).ToString('yyyy-MM-dd') | Should -BeExactly '2026-12-02'
      }
      if ($yaml.PackageLocale -ceq 'zh-CN') { $yaml.ReleaseNotes.ReplaceLineEndings("`n") | Should -BeExactly $notes }
    }
  }
}
