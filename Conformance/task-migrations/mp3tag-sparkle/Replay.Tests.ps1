#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'Mp3tag Sparkle migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}

    # Replace only the transport in replay-owned copies of the real startup hook.
    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $modules = Split-Path -Parent $Owner
      $provider = if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') { 'Dumplings.Plugins/Plugins/Source.Sparkle' } else { 'Source.Sparkle' }
      $startup = Join-Path $modules "$provider/Hooks"
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1" -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh Mp3tag evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Content.Html' -Plugin 'Content.Html', 'Content.Format', 'Source.Sparkle'
    $name = 'FlorianHeidenreich.Mp3tag'
    $baseline = Join-Path $PSScriptRoot 'baseline'
    # The provider unit fixture adds a colliding namespace attribute not present in the vendor feed.
    $feed = (Get-Content -LiteralPath "$PSScriptRoot/../../flat-plugins/Source.Sparkle/Fixtures/Mp3tag.rss.xml" -Raw).Replace(' other:version="99.0"', '')
    $changelog = Get-Content -LiteralPath "$PSScriptRoot/changelog.html" -Raw
    $version = '3.37'
    $x64 = 'https://download.mp3tag.de/mp3tag-v3.37-x64-setup.exe'
    $x86 = 'https://download.mp3tag.de/mp3tag-v3.37-setup.exe'
    $assets = @{ $x64 = 'Synthetic Mp3tag x64 installer bytes'; $x86 = 'Synthetic Mp3tag x86 installer bytes' }
  }

  It '<Case> has state, effects, and manifest parity in checkout and staged Core' -ForEach @(
    @{ Case = 'updated'; PriorVersion = '3.36.1'; Outcome = 'Updated'; WithoutPubDate = $false; Emits = $true }
    @{ Case = 'unchanged'; PriorVersion = '3.37'; Outcome = 'Unchanged'; WithoutPubDate = $false; Emits = $false }
    @{ Case = 'date-fallback'; PriorVersion = '3.36.1'; Outcome = 'Updated'; WithoutPubDate = $true; Emits = $true }
  ) {
    $fixture = @{
      task      = $name
      prior     = @{
        Version   = $PriorVersion
        Installer = @(
          @{ Architecture = 'x64'; InstallerUrl = $x64.Replace("v$version-", "v$PriorVersion-") }
          @{ Architecture = 'x86'; InstallerUrl = $x86.Replace("v$version-", "v$PriorVersion-") }
        )
        Locale    = @()
      }
      feed      = if ($WithoutPubDate) { $feed -replace '<pubDate>Fri, 6 Nov 2026 10:30:00 GMT</pubDate>', '' } else { $feed }
      changelog = $changelog
      assets    = $assets
      commands  = @('Format-Text')
      provider  = $false
    }
    $legacyProject = Join-Path $root "$Case-before-checkout"
    $legacy = Invoke-DryRunLayout $replay checkout $legacyProject $fixture -TaskSource $baseline
    $fixture.provider = $true
    $paths = if ($Emits) { '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$name/$version/$name$_.yaml" } }
    foreach ($layout in 'checkout', 'staged') {
      $project = Join-Path $root "$Case-after-$layout"
      $observation = Invoke-DryRunLayout $replay $layout $project $fixture
      [Text.Json.Nodes.JsonNode]::DeepEquals($legacy, $observation) | Should -BeTrue -Because "$Case $layout must match the old task: $legacy vs $observation"
      Assert-DryRunManifestParity @{ Checkout = $legacyProject; Staged = $project } $paths
    }

    $result = $legacy.ToJsonString() | ConvertFrom-Json
    $result.outcome | Should -BeExactly $Outcome
    $result.accepted | Should -BeTrue
    $result.state.Version | Should -BeExactly $version
    $result.state.Installer.Architecture | Should -Be @('x64', 'x86')
    $result.state.Installer.InstallerUrl | Should -Be @($x64, $x86)
    $result.dryReturns | Should -Be ([int]$Emits)
    if (!$Emits) {
      $result.status | Should -BeNullOrEmpty
      $result.io | Should -BeNullOrEmpty
      $result.state.Locale | Should -BeNullOrEmpty
      return
    }

    $result.status | Should -Contain 'Updated'
    $result.io | Should -Be @('changelog', $x86, $x64)
    $notes = ($result.state.Locale | Where-Object { $_.Locale -ceq 'en-US' -and $_.Key -ceq 'ReleaseNotes' }).Value
    $notes | Should -BeExactly "FIX: Alpha release note.`nCHG: Second release note with a continuation line."
    if ($WithoutPubDate) { $result.state.ReleaseTime | Should -BeExactly '2026-11-06' }
    else { ([datetime]$result.state.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-11-06T10:30:00Z').ToUniversalTime() }

    $manifestRoot = Join-Path $legacyProject "Outputs/WinGet/$name/$version"
    foreach ($file in Get-ChildItem -LiteralPath $manifestRoot -File -Filter '*.yaml') {
      $yaml = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        @($yaml.Installers) | Should -HaveCount 2
        foreach ($entry in $yaml.Installers) {
          $url = if ($entry.Architecture -ceq 'x64') { $x64 } else { $entry.Architecture | Should -BeExactly 'x86'; $x86 }
          $entry.InstallerUrl | Should -BeExactly $url
          $entry.InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($assets[$url]))))
        }
        ([datetime]$yaml.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-11-06'
      }
      if ($yaml.ManifestType -eq 'defaultLocale') { $yaml.ReleaseNotes.ReplaceLineEndings("`n") | Should -BeExactly $notes }
    }
  }
}
