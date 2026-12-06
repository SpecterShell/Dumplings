#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [Parameter(Mandatory)][string]$CheckoutStore,
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string[]]$Plugin
)

Import-Module (Join-Path $Stage 'PluginLayout.psm1') -Scope Local -ErrorAction Stop
$Expected = Read-DumplingsPluginStore -Path $CheckoutStore -Plugin $Plugin
$Actual = Read-DumplingsPluginStore -Path $Stage
$Actual.Order | Should -BeExactly $Expected.Order
foreach ($Id in $Expected.Order) {
  (& "$PSScriptRoot/Get-StoreOwnerFileMap.ps1" $Actual.Plugins[$Id].Directory -IncludeDevelopment) |
    Should -BeExactly (& "$PSScriptRoot/Get-StoreOwnerFileMap.ps1" $Expected.Plugins[$Id].Directory) -Because "the export must preserve $Id byte for byte"
}
Test-Path -LiteralPath (Join-Path $Stage 'Plugins.psd1') | Should -BeFalse
