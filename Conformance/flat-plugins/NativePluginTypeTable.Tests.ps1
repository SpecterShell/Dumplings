#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'adapter', Justification = 'Pester shares BeforeAll data with It and AfterAll blocks.')]
param()

Describe 'Native plugin type table ownership' -Skip:(-not $IsWindows) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $build = Join-Path $root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $stage = & $build -Destination (Join-Path $TestDrive 'type-table') -Plugin Installer.TigerSetup
    $manifest = Join-Path $stage.FullName 'Plugins/Installer.TigerSetup/Installer.TigerSetup.psd1'
    $adapter = Import-Module -Name $manifest -PassThru
  }

  AfterAll {
    if ($adapter) { Remove-Module -ModuleInfo $adapter }
  }

  It 'passes one adapter-owned table to probe, inspection, and expansion across descriptors' {
    Mock Invoke-IndependentInstallerCommand -ModuleName Installer.TigerSetup {
      if ($Command -eq 'Test-TigerSetupInstaller') {
        return ($TypeTable -is [Management.Automation.Runspaces.TypeTable])
      }
      return $TypeTable
    }

    $factory = $adapter.ExportedCommands['New-NativeInstallerFamilyPlugin']
    $first = & $factory
    $second = & $factory
    $path = Join-Path $TestDrive 'placeholder.exe'
    (& $first.Probe $path).Applicability | Should -BeExactly 'match'
    (& $second.Probe $path).Applicability | Should -BeExactly 'match'

    $table = & $first.Operations.Inspect $path @{}
    $table | Should -BeOfType ([Management.Automation.Runspaces.TypeTable])
    [object]::ReferenceEquals($table, (& $second.Operations.Inspect $path @{})) | Should -BeTrue
    [object]::ReferenceEquals($table, (& $second.Operations.Expand $path @{})) | Should -BeTrue
    Should -Invoke Invoke-IndependentInstallerCommand -ModuleName Installer.TigerSetup -Exactly 2 -ParameterFilter {
      $Command -eq 'Test-TigerSetupInstaller' -and [object]::ReferenceEquals($table, $TypeTable)
    }
  }
}
