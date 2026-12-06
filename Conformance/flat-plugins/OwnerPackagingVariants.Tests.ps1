#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Independent plugin variant owners' -Tag Offline {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Checkout = Join-Path $Root 'Modules/Dumplings.Plugins'
    Import-Module "$Root/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
    Import-Module "$Root/Core/Libraries/PluginLayout.psm1" -ErrorAction Stop
  }

  It 'exports the variant as a distinct owner and includes its host exactly once' {
    $Stage = Export-DumplingsPluginStore -StorePath $Checkout -Plugin Installer.MSI.InProcess -DestinationPath "$TestDrive/variant"
    $Layout = Read-DumplingsPluginStore -Path $Stage.FullName
    $Layout.Order | Should -Contain 'Installer.MSI'
    @($Layout.Order | Where-Object { $_ -ceq 'Installer.MSI' }) | Should -HaveCount 1
    [array]::IndexOf($Layout.Order, 'Installer.MSI') | Should -BeLessThan ([array]::IndexOf($Layout.Order, 'Installer.MSI.InProcess'))
    $Layout.Plugins['Installer.MSI'].Runtime | Should -BeNullOrEmpty
    $Layout.Plugins['Installer.MSI.InProcess'].Runtime | Should -BeExactly 'Runtime.ps1'
    Test-Path -LiteralPath "$($Layout.Root)/Installer.MSI.InProcess/Installer.MSI.InProcess.psd1" -PathType Leaf | Should -BeTrue
    Test-Path -LiteralPath "$($Layout.Root)/Installer.MSI/Installer.MSI.InProcess.psd1" | Should -BeFalse
  }

  It 'rejects two stores claiming the same variant before exporting either store' {
    $Other = [IO.Directory]::CreateDirectory("$TestDrive/other/Plugins/Installer.MSI.InProcess").FullName
    Copy-Item -LiteralPath "$Checkout/Plugins/Installer.MSI.InProcess/Plugin.psd1" -Destination $Other
    $Destination = Join-Path $TestDrive 'duplicate'
    { Export-DumplingsPluginStore -StorePath $Checkout, "$TestDrive/other" -Plugin Installer.MSI.InProcess -DestinationPath $Destination } |
      Should -Throw "*Duplicate plugin 'Installer.MSI.InProcess'*"
    Test-Path -LiteralPath $Destination | Should -BeFalse
  }
}
