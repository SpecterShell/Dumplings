#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Dot-source selected checkout plugins into the current offline test scope.
.PARAMETER Plugin
  Plugin IDs to select. Only these plugins and their declared dependencies load.
.PARAMETER StorePath
  Checkout or installed store directory. Defaults to the composition's plugin checkout.
.PARAMETER PassThru
  Return any family descriptors declared by the loaded plugins.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][Alias('Plugin')][string[]]$DumplingsTestPlugin,
  [Alias('StorePath')][string]$DumplingsTestStorePath = (Join-Path $PSScriptRoot '../../Modules/Dumplings.Plugins'),
  [Alias('PassThru')][switch]$DumplingsTestPassThru
)

try {
  $DumplingsTestCore = Join-Path $PSScriptRoot '../../Core/Libraries'
  Import-Module (Join-Path $DumplingsTestCore 'PluginStore.psm1') -ErrorAction Stop
  Import-Module (Join-Path $DumplingsTestCore 'Logging.psm1') -Global -ErrorAction Stop
  Import-Module powershell-yaml -ErrorAction Stop
  if ($Global:DumplingsTestPluginRuntime) {
    try { $Global:DumplingsTestPluginRuntime.Dispose() } catch { $null = $_ }
    $Global:DumplingsTestPluginRuntime = $null
  }
  $DumplingsTestPresetRoot = [IO.Directory]::CreateTempSubdirectory('Dumplings-TestPreset-').FullName
  $DumplingsTestPreset = Join-Path $DumplingsTestPresetRoot 'Runner.yaml'
  $null = & (Join-Path $PSScriptRoot 'New-DumplingsTestPreset.ps1') -Path $DumplingsTestPreset -Store @{ checkout = $DumplingsTestStorePath } -Plugin $DumplingsTestPlugin
  $DumplingsTestPlan = Get-DumplingsPluginLoadPlan -Path $DumplingsTestPreset
  foreach ($DumplingsTestEntry in $DumplingsTestPlan.Entries) {
    foreach ($DumplingsTestModPath in $DumplingsTestEntry.Modules) {
      $DumplingsTestModName = [IO.Path]::GetFileNameWithoutExtension($DumplingsTestModPath)
      $DumplingsTestExpected = [IO.Path]::GetFullPath($DumplingsTestModPath)
      Get-Module -Name $DumplingsTestModName -All | Where-Object {
        $_.Path -and [IO.Path]::GetFullPath($_.Path) -ine $DumplingsTestExpected
      } | Remove-Module -Force -ErrorAction Ignore
    }
  }
  $DumplingsTestResult = . Import-DumplingsPluginLoadPlan -Plan $DumplingsTestPlan -PassThru:$DumplingsTestPassThru
  if ($DumplingsTestResult -and $DumplingsTestResult.PSObject.Properties['Runtime'] -and $DumplingsTestResult.Runtime) {
    $Global:DumplingsTestPluginRuntime = $DumplingsTestResult.Runtime
  }
  if ($DumplingsTestPassThru) { $DumplingsTestResult }
} finally {
  if ($DumplingsTestPresetRoot) {
    [IO.File]::Delete($DumplingsTestPreset)
    [IO.Directory]::Delete($DumplingsTestPresetRoot)
  }
  Remove-Variable -Name DumplingsTestPlugin, DumplingsTestStorePath, DumplingsTestPassThru, DumplingsTestCore,
  DumplingsTestPresetRoot, DumplingsTestPreset, DumplingsTestPlan, DumplingsTestResult -Scope Local -ErrorAction Ignore
}
