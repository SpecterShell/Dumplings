#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Pinned installer parity harness' {
  BeforeAll {
    $Script = Join-Path $PSScriptRoot 'Measure-InstallerRangeParity.ps1'
    . "$PSScriptRoot/../../../Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
  }

  It 'fails before staging when the real catalog fixture bytes do not match' {
    $Saved = $env:DUMPLINGS_TEST_FIXTURE_ROOT
    $env:DUMPLINGS_TEST_FIXTURE_ROOT = $TestDrive
    try {
      $Relative = Resolve-DumplingsTestFixtureCatalogPath -Name 'ScreenToGif-2.43.2-x64.msi'
      $Path = Resolve-DumplingsTestFixturePath -RelativePath $Relative -EnsureParent
      [IO.File]::WriteAllBytes($Path, [byte[]](1, 2, 3))
      $Out = Join-Path $TestDrive 'must-not-stage'
      { & $Script -Case MSI -OutputDirectory $Out } | Should -Throw '*Fixture pin mismatch*'
      Test-Path -LiteralPath $Out | Should -BeFalse
    } finally { $env:DUMPLINGS_TEST_FIXTURE_ROOT = $Saved }
  }
}
