#Requires -Version 7.4
<#
.SYNOPSIS
  Compare cold runspace imports in separate pwsh processes. No task or parser runs.
.PARAMETER StageRoot
  A staged installation containing the selected plugins.
.PARAMETER Plugin
  Plugin IDs present in both the checkout and staged installation.
.PARAMETER Samples
  Number of fresh processes per loader.
#>
param (
  [Parameter(Mandatory)][string]$StageRoot,
  [Parameter(Mandatory)][string[]]$Plugin,
  [ValidateRange(1, 20)][int]$Samples = 3
)
$ErrorActionPreference = 'Stop'
$Stage = (Get-Item -LiteralPath $StageRoot).FullName
$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$Helper = Join-Path $Root 'Utilities/Testing/Import-DumplingsTestPlugins.ps1'
$Checkout = Join-Path $Root 'Modules/Dumplings.Plugins'
foreach ($Sample in 1..$Samples) {
  foreach ($Loader in 'Checkout', 'Staged') {
    $Store = $Loader -eq 'Checkout' ? $Checkout : $Stage
    $Record = & (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -Command {
      param ($Mode, $Helper, $Store, $Selection)
      $ErrorActionPreference = 'Stop'
      $WarningPreference = 'SilentlyContinue'
      $Clock = [Diagnostics.Stopwatch]::StartNew()
      . $Helper -StorePath $Store -Plugin ($Selection.Split(','))
      $Clock.Stop()
      [ordered]@{
        Loader              = $Mode
        ElapsedMilliseconds = $Clock.ElapsedMilliseconds
        PeakWorkingSetBytes = [Diagnostics.Process]::GetCurrentProcess().PeakWorkingSet64
        Modules             = @((Get-Module -All).Name | Sort-Object -Unique)
        Assemblies          = @([AppDomain]::CurrentDomain.GetAssemblies().GetName().Name | Sort-Object -Unique)
      } | ConvertTo-Json -Compress
    } -args $Loader, $Helper, $Store, ($Plugin -join ',')
    if ($LASTEXITCODE) { throw "$Loader import failed." }
    $Record | ConvertFrom-Json
  }
}
