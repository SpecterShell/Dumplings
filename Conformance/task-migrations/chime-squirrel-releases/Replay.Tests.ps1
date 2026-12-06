#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$EvidencePath)

Describe 'Chime Squirrel RELEASES migration under Core' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $SharedAddReplayHooks = ${function:Add-DryRunReplayHooks}
    $handler = Join-Path $PSScriptRoot '../../flat-plugins/Source.SquirrelReleases/SquirrelReleasesFixtureHandler.cs'

    function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
      & $SharedAddReplayHooks $Replay $Owner
      $hooks = Join-Path $Owner 'Hooks'
      Move-Item -LiteralPath "$hooks/AfterTask.ps1" -Destination "$hooks/CaptureAfterTask.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/BeforeTask.ps1", "$PSScriptRoot/AfterTask.ps1" -Destination $hooks
      $startup = $hooks
      if ((Split-Path -Leaf $Owner) -eq 'Z.Replay') {
        $startup = Join-Path (Split-Path -Parent $Owner) 'Dumplings.Plugins/Plugins/Source.SquirrelReleases/Hooks'
      }
      Move-Item -LiteralPath "$startup/RunnerStarting.ps1" -Destination "$startup/OriginalRunnerStarting.ps1"
      Copy-Item -LiteralPath "$PSScriptRoot/RunnerStarting.ps1", $handler -Destination $startup
    }

    $root = if ($EvidencePath) {
      if (Test-Path -LiteralPath $EvidencePath) { throw 'Use a fresh Chime evidence directory.' }
      [IO.Directory]::CreateDirectory($EvidencePath).FullName
    } else { $TestDrive }
    $replay = New-DryRunReplay -Root $root -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" `
      -HookOwner 'Source.SquirrelReleases' -Plugin 'Source.SquirrelReleases'
    $name = 'Amazon.Chime'
    $feed = Get-Content -LiteralPath "$PSScriptRoot/RELEASES" -Raw
    $version = '5.23.32138'
    $url = 'https://clients.chime.aws/win-nme/Chime-5.23.32138.exe'
    $body = 'Synthetic Amazon Chime x86 installer bytes'
  }

  It '<Outcome> has frozen state, effects, and manifest parity in checkout and stage' -ForEach @(
    @{ Outcome = 'Updated'; PriorVersion = '5.23.32129'; Emits = $true }
    @{ Outcome = 'Unchanged'; PriorVersion = '5.23.32138'; Emits = $false }
  ) {
    $case = $Outcome.ToLowerInvariant()
    $fixture = @{
      task = $name; source = 'https://clients.chime.aws/win-nme/RELEASES'; feed = $feed; url = $url; body = $body
      prior    = @{
        Version = $PriorVersion; Locale = @()
        Installer = @(@{ InstallerType = 'exe'; InstallerUrl = $url.Replace($version, $PriorVersion) })
      }
      commands = @('ConvertFrom-SquirrelReleases', 'Read-ResponseContent')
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
    $observation.state.Installer[0].InstallerType | Should -BeExactly 'exe'
    $observation.state.Installer[0].InstallerUrl | Should -BeExactly $url
    $observation.state.Locale | Should -BeNullOrEmpty
    $observation.dryReturns | Should -Be ([int]$Emits)
    if (!$Emits) {
      $observation.status | Should -BeNullOrEmpty
      $observation.io | Should -BeNullOrEmpty
      return
    }

    $observation.status | Should -Be @('Updated', 'Changed')
    $observation.io | Should -Be @($url)
    foreach ($path in $paths) {
      $yaml = Get-Content -LiteralPath (Join-Path $before "Outputs/WinGet/$path") -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -ne 'installer') { continue }
      $yaml.Installers | Should -HaveCount 1
      $entry = $yaml.Installers[0]
      ($entry.Architecture ?? $yaml.Architecture) | Should -BeExactly 'x86'
      ($entry.InstallerType ?? $yaml.InstallerType) | Should -BeExactly 'exe'
      ($entry.InstallerUrl ?? $yaml.InstallerUrl) | Should -BeExactly $url
      ($entry.InstallerSha256 ?? $yaml.InstallerSha256) | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
      ([datetime]($entry.ReleaseDate ?? $yaml.ReleaseDate)).ToString('yyyy-MM-dd') | Should -BeExactly '2026-05-28'
    }
  }
}
