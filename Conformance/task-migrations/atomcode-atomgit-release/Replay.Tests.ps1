#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'AtomCode AtomGit release migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $sharedReplayHooks = ${function:Add-DryRunReplayHooks}
    $handler = Join-Path $PSScriptRoot '../../flat-plugins/Source.GitLabRelease/GitLabReleaseFixtureHandler.cs'

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $sharedReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $modules = Split-Path -Parent $Owner
      $provider = if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') { 'Dumplings.Plugins/Plugins/Source.AtomGitRelease' } else { 'Source.AtomGitRelease' }
      $startup = Join-Path $modules "$provider/Hooks"
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1", $handler -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh AtomCode evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Content.Html' -Plugin 'Source.AtomGitRelease', 'Content.Html', 'Content.Format', 'Content.Text'
    $name = 'AtomGit.AtomCode'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/latest.json" -Raw
    $version = '5.2.10'
    $url = 'https://atomgit.com/atomgit_atomcode/atomcode/releases/download/v5.2.10/atomcode-v5.2.10-windows-x64.exe'
    $body = 'Synthetic AtomCode x64 portable bytes'
  }

  It '<Outcome> matches the frozen task in checkout and the relocated stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '5.2.9'; Flags = @('Updated', 'Changed') }
    @{ Outcome = 'Changed'; PriorVersion = '5.2.10'; Flags = @('Changed') }
    @{ Outcome = 'Unchanged'; PriorVersion = '5.2.10'; Flags = @() }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $emits = $Outcome -ceq 'Updated'
    $previousUrl = $url.Replace($version, $PriorVersion)
    if ($Outcome -ceq 'Changed') { $previousUrl = $previousUrl.Replace('-windows-x64.exe', '-win-x64.exe') }
    $fixture = @{
      task = $name; source = 'https://api.atomgit.com/api/v5/repos/atomgit_atomcode/atomcode/releases/latest'
      feed = $feed; url = $url; body = $body; provider = $false
      commands = @('ConvertTo-UnescapedUri', 'Convert-MarkdownToHtml', 'Get-TextContent', 'Format-Text')
      prior    = @{
        Version = $PriorVersion; Locale = @()
        Installer = @(@{ Architecture = 'x64'; InstallerType = 'portable'; InstallerUrl = $previousUrl })
      }
    }
    $before = Join-Path $root "$case-before-checkout"
    $legacy = Invoke-DryRunLayout $replay checkout $before $fixture -TaskSource "$PSScriptRoot/baseline"
    $paths = if ($Emits) { '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$name/$version/$name$_.yaml" } }
    $fixture.provider = $true
    foreach ($layout in 'checkout', 'staged') {
      $after = Join-Path $root "$case-after-$layout"
      $result = Invoke-DryRunLayout $replay $layout $after $fixture
      [Text.Json.Nodes.JsonNode]::DeepEquals($legacy, $result) | Should -BeTrue -Because "$case $layout must match the frozen observation: $legacy vs $result"
      Assert-DryRunManifestParity @{ Checkout = $before; Staged = $after } $paths
    }

    $observation = $legacy.ToJsonString() | ConvertFrom-Json
    $observation.outcome | Should -BeExactly $Outcome
    $observation.accepted | Should -BeTrue
    $observation.state.Version | Should -BeExactly $version
    $observation.state.Installer | Should -HaveCount 1
    $observation.state.Installer[0].Architecture | Should -BeExactly 'x64'
    $observation.state.Installer[0].InstallerType | Should -BeExactly 'portable'
    $observation.state.Installer[0].InstallerUrl | Should -BeExactly $url
    $observation.dryReturns | Should -Be ([int]$Emits)
    if ($Outcome -ceq 'Unchanged') {
      $observation.state.ReleaseTime | Should -BeNullOrEmpty
      $observation.state.Locale | Should -BeNullOrEmpty
      $observation.status | Should -BeNullOrEmpty
      $observation.io | Should -BeNullOrEmpty
      return
    }

    $observation.status | Should -Be $Flags
    ([datetime]$observation.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-11-30T12:25:59Z').ToUniversalTime()
    $notes = $observation.state.Locale | Where-Object { $_.Locale -ceq 'zh-CN' -and $_.Key -ceq 'ReleaseNotes' }
    $notes.Value | Should -BeExactly 'Release v5.2.10'
    $notesUrl = $observation.state.Locale | Where-Object { $_.Locale -ceq 'zh-CN' -and $_.Key -ceq 'ReleaseNotesUrl' }
    $notesUrl.Value | Should -BeExactly 'https://atomgit.com/atomgit_atomcode/atomcode/releases/v5.2.10'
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
        ($entry.Architecture ?? $yaml.Architecture) | Should -BeExactly 'x64'
        ($entry.InstallerType ?? $yaml.InstallerType) | Should -BeExactly 'portable'
        $entry.InstallerUrl | Should -BeExactly $url
        $entry.InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
        ([datetime]($entry.ReleaseDate ?? $yaml.ReleaseDate)).ToString('yyyy-MM-dd') | Should -BeExactly '2026-11-30'
      }
      if ($yaml.PackageLocale -ceq 'zh-CN') { $yaml.ReleaseNotes | Should -BeExactly $notes.Value }
    }
  }
}
