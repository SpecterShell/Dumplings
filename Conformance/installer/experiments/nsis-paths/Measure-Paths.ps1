#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param (
  [ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9-]*\z')][string]$Run = ('paths-' + [guid]::NewGuid().ToString('N')),
  [ValidateRange(1, 5)][int]$Rounds = 2,
  [string]$Members,
  [switch]$StageOnly
)

$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
. (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
$Definition = (Import-PowerShellDataFile (Join-Path $PSScriptRoot '../nsis-prebuild/Fixtures.psd1')).Fixtures |
  Where-Object Key -CEQ 'tencent-fresh'
$Fixture = Resolve-DumplingsTestFixturePath -RelativePath $Definition.Path
if ((Get-FileHash -LiteralPath $Fixture).Hash -cne $Definition.Sha256) { throw 'Tencent fixture hash mismatch.' }
if ($Members) { $Members = (Resolve-Path -LiteralPath $Members).Path }

$Root = Join-Path $Repo "Sandbox/Evidence/nsis-native-experiments/paths/$Run"
if (Test-Path -LiteralPath $Root) { throw "Expected a fresh evidence directory: $Root" }
$null = [IO.Directory]::CreateDirectory($Root)
$Config = Join-Path $Root 'input.json'
@{ Path = $Fixture; Sha256 = $Definition.Sha256; Options = $Definition.Options } |
  ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Config

function Convert-StageText ([string]$Text, [string]$Old, [string]$New) {
  $Index = $Text.IndexOf($Old, [StringComparison]::Ordinal)
  if ($Index -lt 0 -or $Text.IndexOf($Old, $Index + $Old.Length, [StringComparison]::Ordinal) -ge 0) {
    throw "Expected one stage-only edit anchor: $Old"
  }
  $Text.Remove($Index, $Old.Length).Insert($Index, $New)
}

# Restore the original setter in the control stage only. The production stage
# supplies the candidate without any path-semantics edits.
$StockSynopsis = '    Update a compiled NSIS variable and keep the derived install paths in sync'
$FixedSynopsis = '    Write a compiled NSIS variable and track the inferred installation directory'
$StockSetterTail = @'
  $VariableLayout = Get-NSISVariableLayout -State $State
  $SavedOutDir = $VariableLayout.SavedOutDir

  switch ($Index) {
    $Script:NSIS_PREDEFINED_VAR_INSTDIR {
      $State.Variables[$Script:NSIS_PREDEFINED_VAR_OUTDIR] = $Value
      if ($null -ne $SavedOutDir) { $State.Variables[$SavedOutDir] = $Value }
      if (-not [string]::IsNullOrWhiteSpace($Value)) { $State.Metadata.DefaultInstallLocation = $Value }
    }
    $Script:NSIS_PREDEFINED_VAR_OUTDIR { if ($null -ne $SavedOutDir) { $State.Variables[$SavedOutDir] = $Value } }
    default { }
  }
  if ($null -ne $SavedOutDir -and $Index -eq $SavedOutDir) { $State.Variables[$Script:NSIS_PREDEFINED_VAR_OUTDIR] = $Value }
'@
$FixedSetterTail = @'
  if ($Index -eq $Script:NSIS_PREDEFINED_VAR_INSTDIR) {
    # Retain the simulator's initial directory inference. After seeding, SetOutPath
    # writes only $OUTDIR. Recursive File bytecode explicitly saves/restores $_OUTDIR.
    $SavedOutDir = (Get-NSISVariableLayout -State $State).SavedOutDir
    $State.Variables[$Script:NSIS_PREDEFINED_VAR_OUTDIR] = $Value
    if ($null -ne $SavedOutDir) { $State.Variables[$SavedOutDir] = $Value }
    if (-not [string]::IsNullOrWhiteSpace($Value)) { $State.Metadata.DefaultInstallLocation = $Value }
  }
'@

$Stages = @{}
foreach ($Variant in 'baseline', 'separated') {
  $Assembly = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin Installer.NSIS.InProcess -Destination (Join-Path $Root "$Variant-stage")
  $Stages[$Variant] = $Assembly.FullName
  $Owner = Join-Path $Assembly.FullName 'Plugins/Installer.NSIS.InProcess'
  $Facade = Join-Path $Owner 'Libraries/Installers/NSIS.psm1'
  $Anchor = '    $Simulation = Invoke-NSISStaticSimulation @SimulationArguments'
  $ObservedFacade = Convert-StageText -Text ([IO.File]::ReadAllText($Facade)) -Old $Anchor -New ($Anchor + [char]10 + '    $Script:NsisPathProbeState = $Simulation.State')
  [IO.File]::WriteAllText($Facade, $ObservedFacade)
  if ($Variant -eq 'baseline') {
    $Simulator = Join-Path $Owner 'Libraries/Installers/NSISSimulation.psm1'
    $Text = [IO.File]::ReadAllText($Simulator)
    $LineEnding = $Text.Contains([string]([char]13) + [char]10) ? ([string]([char]13) + [char]10) : [string][char]10
    $Text = Convert-StageText -Text $Text -Old $FixedSynopsis -New $StockSynopsis
    $Text = Convert-StageText -Text $Text -Old ($FixedSetterTail -replace '\r?\n', $LineEnding) -New ($StockSetterTail -replace '\r?\n', $LineEnding)
    [IO.File]::WriteAllText($Simulator, $Text)
  }
}

if ($StageOnly) { $Root; return }
$Worker = Join-Path $PSScriptRoot 'Invoke-PathSample.ps1'
for ($Round = 0; $Round -lt $Rounds; $Round++) {
  $Order = if ($Round % 2) { 'separated', 'baseline' } else { 'baseline', 'separated' }
  foreach ($Variant in $Order) {
    $Arguments = @('-NoProfile', '-NonInteractive', '-File', $Worker, '-Stage', $Stages[$Variant], '-Config', $Config)
    if ($Round -eq 0) {
      $Observation = [IO.Directory]::CreateDirectory((Join-Path $Root $Variant)).FullName
      $Arguments += @('-Observation', $Observation)
      if ($Members) { $Arguments += @('-Members', $Members) }
    }
    $Measured = & (Join-Path $PSHOME 'pwsh') @Arguments
    if ($LASTEXITCODE) { throw "Sample $Variant/$Round failed: $Root" }
    $Sample = $Measured | ConvertFrom-Json -AsHashtable
    [pscustomobject]([ordered]@{ Round = $Round; Variant = $Variant } + $Sample) |
      Export-Csv -LiteralPath (Join-Path $Root 'samples.csv') -Append -NoTypeInformation
    $Measured
  }
}
$Root
