#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll values with It blocks.')]
param()

Describe 'HP.HPCMSL checkout and relocated HTML dry-run parity' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    # Reference set from winget-pkgs at da7953990d5120706510951fa42dcf4f9f7e4a69 (license: ../reference/LICENSE).
    $replay = New-DryRunReplay -Root $TestDrive -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/reference" -HookOwner 'Content.Html' -Plugin 'Content.Html', 'Content.Format'
    $name = 'HP.HPCMSL'
    $version = '1.9.2'
    $url = 'https://downloads.example.invalid/cmsl/hp-cmsl-1.9.2.exe'
    $body = 'synthetic HP.HPCMSL 1.9.2 installer bytes'
    $notes = 'Improves inventory & policy refresh.'
  }

  It '<Outcome> matches in both layouts and only fetches the needed pages' -ForEach @(
    @{ Outcome = 'Unchanged'; PriorVersion = '1.9.2'; PriorUrl = 'https://downloads.example.invalid/cmsl/hp-cmsl-1.9.2.exe'; Emits = $false }
    @{ Outcome = 'Updated'; PriorVersion = '1.9.1'; PriorUrl = 'https://hpia.hpcloud.hp.com/downloads/cmsl/hp-cmsl-1.9.1.exe'; Emits = $true }
  ) {
    $fixture = @{
      task = $name; url = $url; body = $body
      prior    = @{ Version = $PriorVersion; Installer = @(@{ InstallerUrl = $PriorUrl }); Locale = @() }
      commands = @('Get-TextContent', 'Format-Text')
    }
    $run = Invoke-DryRunParity $replay $Outcome $fixture
    $observed = $run.Observed
    $observed.outcome | Should -BeExactly $Outcome
    $observed.accepted | Should -BeTrue
    $observed.state.Version | Should -BeExactly $version
    $observed.state.Installer[0].InstallerUrl | Should -BeExactly $url
    $observed.dryReturns | Should -Be ([int]$Emits)

    if (!$Emits) {
      $observed.status | Should -BeNullOrEmpty
      $observed.io | Should -Be @('download')
      Assert-DryRunManifestParity $run
      return
    }

    $observed.status | Should -Contain 'Updated'
    $observed.io | Should -Be @('download', 'changelog', 'installer')
    $observed.state.ReleaseTime | Should -BeExactly '2026-12-01'
    $locale = $observed.state.Locale | Where-Object { $_.Locale -ceq 'en-US' -and $_.Key -ceq 'ReleaseNotes' }
    $locale.Value | Should -BeExactly $notes

    $paths = '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$name/offline-pub/$name$_.yaml" }
    Assert-DryRunManifestParity $run $paths
    $dir = Join-Path $run.Staged "Outputs/WinGet/$name/offline-pub"
    foreach ($file in Get-ChildItem -LiteralPath $dir -File -Filter '*.yaml') {
      $yaml = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $name
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        @($yaml.Installers) | Should -HaveCount 1
        $entry = $yaml.Installers[0]
        ($entry.Architecture ?? $yaml.Architecture) | Should -BeExactly 'x86'
        ($entry.InstallerUrl ?? $yaml.InstallerUrl) | Should -BeExactly $url
        ($entry.InstallerSha256 ?? $yaml.InstallerSha256) |
          Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
        ([datetime]($entry.ReleaseDate ?? $yaml.ReleaseDate)).ToString('yyyy-MM-dd') | Should -BeExactly '2026-12-01'
      }
      if ($yaml.ManifestType -eq 'defaultLocale') { $yaml.ReleaseNotes | Should -BeExactly $notes }
    }
  }
}
