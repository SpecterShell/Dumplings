#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Standalone external parser composition' -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')

    $plugins = 'Installer.AdvancedInstaller.InProcess', 'Installer.Inno.InProcess', 'Installer.NSIS.InProcess',
    'Installer.QtInstallerFramework.InProcess', 'Installer.SetupFactory.InProcess'
    $familyIds = 'advanced-installer', 'inno', 'nsis', 'qt-installer-framework', 'setup-factory'
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $assembled = & $build -Destination (Join-Path $TestDrive 'assembled') -Plugin ($plugins + 'Installer.Toolkit')
    $stage = Join-Path $TestDrive 'relocated composition'
    Move-Item -LiteralPath $assembled.FullName -Destination $stage

    $support = Join-Path $PSScriptRoot 'Support'
    Copy-Item -LiteralPath (Join-Path $support 'ChildProcessLimit.cs'), (Join-Path $support 'Invoke-ExternalParserComposition.ps1') -Destination $TestDrive
    $proof = Join-Path $TestDrive 'Invoke-ExternalParserComposition.ps1'
    $plain = Join-Path $TestDrive 'not an installer.exe'
    [IO.File]::WriteAllText($plain, 'plain text')
    $bongo = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'BongoCat_1.1.0_x64-setup.exe')

    function Invoke-CompositionCheck ([string]$Fixture, [string]$Operation) {
      Push-Location -LiteralPath $TestDrive
      try {
        $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File $proof -Stage $stage -Fixture $Fixture -Operation $Operation 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
      } finally {
        Pop-Location
      }
      $result = $output | ConvertFrom-Json -AsHashtable
      $result.ChildCreationError | Should -Be 1816
      $result.Families | Should -Be $familyIds
      @($result.Route.Evidence.Family | Sort-Object) | Should -Be $familyIds
      $result.Route
    }
  }

  It 'relocates only the five parser plugins and the host toolkit, without a worker' {
    (Get-ChildItem -LiteralPath (Join-Path $stage 'Plugins') -Directory | Sort-Object Name).Name | Should -Be ($plugins + 'Installer.Toolkit')
    @(Get-ChildItem -LiteralPath $stage -Recurse -File -Include Cli.ps1, Invoke-Worker.ps1, InstallerBridge.psm1) | Should -HaveCount 0
  }

  It 'returns a clean mismatch from every family for a plain file named like an installer' {
    $route = Invoke-CompositionCheck -Fixture $plain -Operation Detect
    $route.Applicability | Should -BeExactly 'mismatch'
    $route.Candidates | Should -HaveCount 0
    $route.Family | Should -BeNullOrEmpty
    $route.DiagnosticKind | Should -BeNullOrEmpty
    $route.Result | Should -BeNullOrEmpty
    foreach ($entry in $route.Evidence) {
      $entry.Applicability | Should -BeExactly 'mismatch' -Because "$($entry.Family) probed an unrelated file"
    }
  }

  It 'automatically inspects the BongoCat NSIS golden while all unrelated probes decline it' {
    if (-not (Test-Path -LiteralPath $bongo -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $bongo"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $bongo) | Should -BeExactly 'C83F2963CB38056273AA98731704C8DA650A4BB5BEBE4262B4887BA2DB76A935'
    $fixture = Copy-Item -LiteralPath $bongo -Destination $TestDrive -PassThru
    $route = Invoke-CompositionCheck -Fixture $fixture.FullName -Operation Inspect
    $route.Family | Should -BeExactly 'nsis'
    $route.Applicability | Should -BeExactly 'match'
    $route.Candidates | Should -Be @('nsis')
    $route.DiagnosticKind | Should -BeNullOrEmpty -Because $route.DiagnosticMessage
    ($route.Evidence | Where-Object Family -EQ 'nsis').Role | Should -BeExactly 'outer'
    foreach ($entry in $route.Evidence | Where-Object Family -NE 'nsis') {
      $entry.Applicability | Should -BeExactly 'mismatch' -Because "$($entry.Family) probed a real NSIS installer"
    }
    $route.Result.InstallerType | Should -BeExactly 'nullsoft'
    $route.Result.DisplayName | Should -BeExactly 'BongoCat'
    $route.Result.DisplayVersion | Should -BeExactly '1.1.0'
    $route.Result.ProductCode | Should -BeExactly 'BongoCat'
    $route.Result.Publisher | Should -BeExactly 'ayangweb'
  }
}
