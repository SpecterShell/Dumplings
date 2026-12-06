#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'CTerm Gitee release migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}
    $handler = Join-Path $PSScriptRoot '../../flat-plugins/Source.GiteeRelease/GiteeReleaseFixtureHandler.cs'

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $startup = $hooks
      if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') {
        $startup = Join-Path (Split-Path -Parent $Owner) 'Dumplings.Plugins/Plugins/Source.GiteeRelease/Hooks'
      }
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1", $handler -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh CTerm evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Source.GiteeRelease' -Plugin 'Source.GiteeRelease', 'Content.Format'
    $name = 'CTerm.CTerm'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/latest.json" -Raw
    $version = '4.1.3'
    $releasePage = "https://gitee.com/devcpp/cterm/releases/tag/v$version"
    $url = "https://gitee.com/devcpp/cterm/releases/download/v$version/CTerm-$version.exe"
    $body = 'Synthetic CTerm x86 installer bytes'
  }

  It '<Outcome> has frozen state, effects, and manifest parity in checkout and stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '4.1.2'; Flags = @('Updated', 'Changed') }
    @{ Outcome = 'Changed'; PriorVersion = '4.1.3'; Flags = @('Changed') }
    @{ Outcome = 'Unchanged'; PriorVersion = '4.1.3'; Flags = @() }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $emits = $Outcome -ceq 'Updated'
    $previous = $url.Replace($version, $PriorVersion)
    if ($Outcome -ceq 'Changed') { $previous = $previous.Replace('.exe', '-previous.exe') }
    $fixture = @{
      task = $name; repository = 'devcpp/cterm'; source = 'https://gitee.com/api/v5/repos/devcpp/cterm/releases/latest'
      feed = $feed; url = $url; body = $body
      prior    = @{ Version = $PriorVersion; Locale = @(); Installer = @(@{ InstallerUrl = $previous }) }
      commands = @('ConvertTo-UnescapedUri', 'Format-Text')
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
      (Get-Content -LiteralPath "$after/runner.log" -Raw) | Should -Not -Match 'offline-gitee-test-token|offline-conflicting-global'
    }

    $observation = $legacy.ToJsonString() | ConvertFrom-Json
    $observation.outcome | Should -BeExactly $Outcome
    $observation.accepted | Should -BeTrue
    $observation.state.Version | Should -BeExactly $version
    $observation.state.Installer | Should -HaveCount 1
    $observation.state.Installer[0].InstallerUrl | Should -BeExactly $url
    $observation.dryReturns | Should -Be ([int]$emits)
    @($observation.status) | Should -Be $Flags
    if ($Outcome -ceq 'Unchanged') {
      $observation.state.ReleaseTime | Should -BeNullOrEmpty
      $observation.state.Locale | Should -BeNullOrEmpty
    } else {
      ([datetime]$observation.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-10-13T13:22:46Z').ToUniversalTime()
      $notes = ($observation.state.Locale | Where-Object { $_.Locale -ceq 'zh-CN' -and $_.Key -ceq 'ReleaseNotes' }).Value
      $notes | Should -Match "\A`u{4fee}`u{590d}`u{8fde}`u{63a5}\.\s+`u{4f18}`u{5316}`u{663e}`u{793a}\.\z"
      ($observation.state.Locale | Where-Object Key -CEQ 'ReleaseNotesUrl').Value | Should -BeExactly $releasePage
    }
    if (!$emits) {
      $observation.io | Should -BeNullOrEmpty
      return
    }

    $observation.io | Should -Be @($url)
    foreach ($path in $paths) {
      $yaml = Get-Content -LiteralPath (Join-Path $before "Outputs/WinGet/$path") -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        $yaml.Installers | Should -HaveCount 1
        $entry = $yaml.Installers[0]
        ($entry.Architecture ?? $yaml.Architecture) | Should -BeExactly 'x86'
        ($entry.InstallerType ?? $yaml.InstallerType) | Should -BeExactly 'inno'
        ($entry.InstallerUrl ?? $yaml.InstallerUrl) | Should -BeExactly $url
        ($entry.InstallerSha256 ?? $yaml.InstallerSha256) | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
        ([datetime]($entry.ReleaseDate ?? $yaml.ReleaseDate)).ToString('yyyy-MM-dd') | Should -BeExactly '2026-10-13'
      }
      if ($yaml.PackageLocale -ceq 'zh-CN') { $yaml.ReleaseNotes.ReplaceLineEndings("`n") | Should -BeExactly $notes }
      if ($yaml.ManifestType -eq 'defaultLocale') { $yaml.ReleaseNotesUrl | Should -BeExactly $releasePage }
    }
  }
}
