#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Plugin store export boundaries' {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    Import-Module "$Root/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
    $Store = Join-Path $TestDrive 'checkout'
    $Owner = [IO.Directory]::CreateDirectory("$Store/Plugins/Network.Fixture").FullName
    $null = [IO.Directory]::CreateDirectory("$Owner/Assets/Schemas")
    $null = [IO.Directory]::CreateDirectory("$Owner/Directory.psm1")
    'fixture' | Set-Content -LiteralPath "$Owner/Assets/Schemas/one.json", "$Owner/README.md", "$Owner/LICENSE"
    'throw "The exporter must not execute modules."' | Set-Content -LiteralPath "$Owner/Fixture.psm1"
    $Descriptor = @'
@{
  Id = 'Network.Fixture'
  Version = '1.0.0'
  Description = 'Fixture owner.'
  License = 'MIT'
  PowerShellVersion = '7.4'
  Dependencies = @()
  Modules = @('Fixture.psm1')
}
'@
  }

  It 'rejects <Reason> without creating a partial destination' -ForEach @(
    @{ Reason = 'an undeclared field'; Replace = "Dependencies = @()"; With = "Packaging = @{}"; Message = '*Unknown plugin descriptor field*' }
    @{ Reason = 'an escaping path'; Replace = 'Fixture.psm1'; With = '../Fixture.psm1'; Message = '*Invalid plugin-relative path*' }
    @{ Reason = 'a directory used as a module'; Replace = 'Fixture.psm1'; With = 'Directory.psm1'; Message = "*missing 'Directory.psm1'*" }
    @{ Reason = 'an undeclared initialization filename'; Replace = "Dependencies = @()"; With = "Dependencies = @(); Initialize = 'Unexpected.ps1'"; Message = "*must name 'Initialize.ps1'*" }
    @{ Reason = 'a missing dependency'; Replace = "Dependencies = @()"; With = "Dependencies = @('Network.Missing')"; Message = '*requires missing plugin*' }
    @{ Reason = 'an invalid owner alias'; Replace = 'Network.Fixture'; With = 'Network.Other'; Message = '*ID does not match its directory*' }
  ) {
    $Descriptor.Replace($Replace, $With) | Set-Content -LiteralPath "$Owner/Plugin.psd1"
    $Destination = Join-Path $TestDrive $Reason
    { Export-DumplingsPluginStore -StorePath $Store -Plugin Network.Fixture -DestinationPath $Destination } | Should -Throw $Message
    Test-Path -LiteralPath $Destination | Should -BeFalse
  }

  It 'preserves nested data and never executes the owner during export' {
    $Descriptor | Set-Content -LiteralPath "$Owner/Plugin.psd1"
    $Destination = Join-Path $TestDrive 'export'
    $null = Export-DumplingsPluginStore -StorePath $Store -Plugin Network.Fixture -DestinationPath $Destination
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Store -Stage $Destination -Plugin Network.Fixture
    (Get-Content -LiteralPath "$Destination/Plugins/Network.Fixture/Assets/Schemas/one.json" -Raw).Trim() | Should -BeExactly 'fixture'
  }
}
