#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Owner-preserving plugin distributions' -Tag Unit, Offline {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Store = Join-Path $Root Modules/Dumplings.Plugins
    Import-Module (Join-Path $Root Core/Libraries/PluginStore.psm1) -ErrorAction Stop
    Import-Module (Join-Path $Root Core/Libraries/PluginLayout.psm1) -ErrorAction Stop
  }

  It 'exports <Plugin> with the same owner files and only declared dependency owners' -ForEach @(
    @{ Plugin = 'Installer.Burn' }
    @{ Plugin = 'Installer.AdvancedInstaller.InProcess' }
    @{ Plugin = 'Installer.Inno.InProcess' }
    @{ Plugin = 'Installer.NSIS.InProcess' }
    @{ Plugin = 'Installer.QtInstallerFramework.InProcess' }
    @{ Plugin = 'Installer.SetupFactory.InProcess' }
    @{ Plugin = 'Installer.MSI.InProcess' }
    @{ Plugin = 'Source.GitHubRelease' }
    @{ Plugin = 'Messaging.Core' }
  ) {
    $Destination = Join-Path $TestDrive $Plugin
    $Export = Export-DumplingsPluginStore -StorePath $Store -Plugin $Plugin -DestinationPath $Destination
    $Layout = Read-DumplingsPluginStore -Path $Export.FullName
    $Layout.Plugins.Keys | Should -Contain $Plugin
    foreach ($Id in $Layout.Plugins.Keys) {
      $Source = Join-Path $Store "Plugins/$Id"
      $Target = Join-Path $Export.FullName "Plugins/$Id"
      foreach ($File in Get-ChildItem -LiteralPath $Target -File -Recurse) {
        $Relative = [IO.Path]::GetRelativePath($Target, $File.FullName)
        (Get-FileHash -LiteralPath $File.FullName).Hash | Should -BeExactly (Get-FileHash -LiteralPath (Join-Path $Source $Relative)).Hash
      }
      Test-Path -LiteralPath (Join-Path $Target LICENSE) | Should -BeTrue
      Test-Path -LiteralPath (Join-Path $Target README.md) | Should -BeTrue
      $Layout.Plugins[$Id].Metadata.Keys | Should -Not -Contain 'Packaging'
      $Layout.Plugins[$Id].Metadata.Keys | Should -Not -Contain 'Checkout'
    }
    Test-Path -LiteralPath (Join-Path $Export.FullName Plugins.psd1) | Should -BeFalse
    Test-Path -LiteralPath (Join-Path $Export.FullName 'Core') | Should -BeFalse
  }

  It 'packages the licensed Advanced Installer owner and its source without an export map' {
    $Archive = & (Join-Path $Store Utilities/Export-InstallerPluginArchive.ps1) -Plugin Installer.AdvancedInstaller.InProcess -Destination (Join-Path $TestDrive advanced.zip) -CorePath (Join-Path $Root Core)
    $Zip = [IO.Compression.ZipFile]::OpenRead($Archive.FullName)
    try {
      $Names = @($Zip.Entries.FullName)
      $Names | Should -Contain 'Plugins/Installer.AdvancedInstaller.InProcess/Plugin.psd1'
      $Names | Should -Contain 'Plugins/Installer.AdvancedInstaller.InProcess/LICENSE.GPL2'
      $Names | Should -Contain 'Plugins/Installer.AdvancedInstaller.InProcess/Source/Native/AdvancedInstaller7z/Build.ps1'
      $Names | Should -Contain 'Plugins/Installer.Toolkit/Plugin.psd1'
      $Names | Should -Not -Contain 'Plugins.psd1'
      @($Names | Where-Object { $_ -match '(?:^|/)Export\.psd1$|(?:^|/)Cli\.ps1$|(?:^|/)Invoke-Worker\.ps1$' }) | Should -HaveCount 0
    } finally { $Zip.Dispose() }
  }

  It 'registers native families from a relocated store without building type tables during registration' {
    $Export = Export-DumplingsPluginStore -StorePath $Store -Plugin Installer.Burn -DestinationPath (Join-Path $TestDrive burn)
    $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
      param($Store)
      $ErrorActionPreference = 'Stop'
      $null = . (Join-Path $Store Import-Plugins.ps1)
      $Family = Import-InstallerFamilyPlugin -Path (Join-Path $Store 'Plugins/Installer.Burn/Installer.Burn.psd1')
      $Owner = Get-Module Installer.Burn -All
      if (& $Owner { $null -ne $script:defaultTypeTable }) { throw 'Registration allocated the default type table.' }
      $Registry = New-InstallerFamilyRegistry -Plugin $Family
      $Probe = Invoke-InstallerFamilyOperation -Registry $Registry -Family burn -Operation Detect -Path (Join-Path $PSHOME pwsh.dll)
      if ($Probe.Applicability -cne 'mismatch') { throw 'Negative probe changed.' }
      'Relocated family passed'
    } -args $Export.FullName 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'Relocated family passed'
  }
}
