#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll values with It blocks.')]
param()

BeforeDiscovery {
  $fixture = Get-Content -LiteralPath "$PSScriptRoot/../../task-decisions/tracked.v1.json" -Raw | ConvertFrom-Json -AsHashtable
  $cases = foreach ($id in 'validator-match', 'same-version-new-bytes', 'higher-version') {
    $case = @($fixture.cases | Where-Object id -CEQ $id)
    if ($case.Count -ne 1) { throw "Expected one tracked ABC fixture for $id." }
    @{ Case = $case[0]; Id = $id; TaskName = $fixture.task; Prior = $fixture[$case[0].last]; UserAgent = $fixture.userAgent }
  }
}

Describe 'ABC.PowerExtension checkout and relocated dry-run parity' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    . "$PSScriptRoot/../shared-dry-run/Replay.ps1"
    $replay = New-DryRunReplay -Root $TestDrive -CasePath $PSScriptRoot -ReferencePath "$PSScriptRoot/../reference" -HookOwner 'Network.InstallerTracking'
  }

  It '<Id> produces equal task outcomes and dry manifest bytes' -ForEach $cases {
    $url = $Prior.Installer[0].InstallerUrl
    $version = $Case.body.Split(':')[0]
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Case.body)))
    $emit = 'Submit' -in $Case.expected.effects
    $inputFixture = @{
      task = $TaskName; prior = $Prior; userAgent = $UserAgent; url = $url; body = $Case.body; etag = $Case.etag
      commands = @('Get-PackageTaskInstallerUpdate', 'Read-ProductVersionFromExe')
    }
    $run = Invoke-DryRunParity $replay $Id $inputFixture
    $observed = $run.Observed
    $observed.outcome | Should -BeExactly $Case.expected.outcome
    $observed.accepted | Should -Be $Case.expected.accepted
    ($observed.status -join '|') | Should -BeExactly ($Case.expected.status -join '|')
    @($observed.io | Where-Object { $_ -cne 'ReleaseDate' }) | Should -Be $Case.expected.io
    $observed.state.Version | Should -BeExactly $version
    $observed.state.Installer[0].InstallerSha256 | Should -BeExactly $hash
    $observed.dryReturns | Should -Be ([int]$emit)

    $files = @(if ($emit) { '', '.installer', '.locale.en-US', '.locale.zh-CN' | ForEach-Object { "$TaskName/offline-pub/$TaskName$_.yaml" } })
    Assert-DryRunManifestParity $run $files
    foreach ($file in $files) {
      $yaml = Get-Content -LiteralPath "$($run.Staged)/Outputs/WinGet/$file" -Raw | ConvertFrom-Yaml
      $yaml.PackageIdentifier | Should -BeExactly $TaskName
      $yaml.PackageVersion | Should -BeExactly $version
      if ($yaml.ManifestType -eq 'installer') {
        $yaml.Installers.Architecture | Sort-Object | Should -Be @('x64', 'x86')
        foreach ($entry in $yaml.Installers) {
          ($entry.InstallerUrl ?? $yaml.InstallerUrl) | Should -BeExactly $url
          ($entry.InstallerSha256 ?? $yaml.InstallerSha256) | Should -BeExactly $hash
          ($entry.ProductCode ?? $yaml.ProductCode) | Should -BeExactly 'NativeMessage-ABC'
        }
      }
    }
  }
}
