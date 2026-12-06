#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [string]$Root,
  [string]$HostStage,
  [string]$PluginStage,
  [string]$Fixture,
  [string]$Scratch,
  [string]$Family,
  [string]$Detail,
  [switch]$Standalone
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$env:TEMP = $Scratch
$env:TMP = $Scratch
Set-Location -LiteralPath $Scratch
[Environment]::CurrentDirectory = $Scratch

if ($Standalone) {
  $null = & "$HostStage/Import-Plugins.ps1" -Plugin Installer.MSI
  $Families = @(& "$HostStage/Plugins/Installer.MSI/Libraries/Installers/MsiHostFamily.ps1")
  $Families += @(foreach ($Name in 'Burn', 'InstallShield', 'Wise') {
      Import-InstallerFamilyPlugin -Path "$PluginStage/Plugins/Installer.$Name/Installer.$Name.psd1"
    })
  $Registry = New-InstallerFamilyRegistry -Plugin $Families
} else {
  $null = . "$Root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Installer.MSI, Installer.Burn, Installer.InstallShield, Installer.Wise
}

function Invoke-FamilyProofOperation ($Operation, $Options = @{}, $InputPath = $Fixture, $FamilyId = $Family) {
  if ($Standalone) {
    $Reply = Invoke-InstallerFamilyOperation -Path $InputPath -Family $FamilyId -Registry $Registry -Operation $Operation -Options $Options
    if ($Reply.Family -ine $FamilyId -or $Reply.DiagnosticKind -or $Reply.Applicability -cne 'match') {
      throw "$FamilyId ${Operation}: $($Reply.Applicability) $($Reply.DiagnosticKind) $($Reply.DiagnosticMessage)"
    }
    return $Reply.Result
  }
  $Command = switch ("$FamilyId/$Operation") {
    'Burn/Inspect' { 'Get-BurnInfo' }
    'Burn/Expand' { 'Expand-BurnInstaller' }
    'Wise/Inspect' { 'Get-WiseInfo' }
    'Wise/Expand' { 'Expand-WiseInstaller' }
    'InstallShield/Inspect' { 'Get-InstallShieldInfo' }
    'InstallShield/Expand' { 'Expand-InstallShieldInstaller' }
    'InstallShield/InstallScript' { 'Get-InstallShieldInstallScriptInfo' }
    'msi/Inspect' { 'Get-MsiInstallerInfo' }
    default { throw "Unexpected operation $FamilyId/$Operation." }
  }
  & $Command -Path $InputPath @Options
}

if ($Detail -eq 'Mismatch') {
  if (!$Standalone) { throw 'The mismatch check requires the staged registry.' }
  $Reply = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect
  if ($Reply.Applicability -cne 'mismatch' -or $Reply.Candidates.Count -or $Reply.Evidence.Count -ne 4) {
    throw ('Unexpected marker detection: ' + (ConvertTo-Json -InputObject $Reply -Depth 6 -Compress))
  }
  'ok'
  return
}

$InspectOptions = if ($Family -eq 'InstallShield') { @{ DestinationPath = (Join-Path $Scratch 'inspect') } } else { @{} }
$Info = Invoke-FamilyProofOperation Inspect $InspectOptions
$Evidence = @{
  Metadata              = $Info | Select-Object Family, InstallerType, ProductCode, UpgradeCode, DisplayName, DisplayVersion, Publisher,
  Scope, WritesAppsAndFeaturesEntry, AppsAndFeaturesInstallerType, AppsAndFeaturesProductCode, InstallerSwitches,
  SupportedScopes, ContainerFormat, ContainerRoute, Variant, WiseVariant, HasInstallScript
  Diagnostics           = @($Info.Diagnostics.Id)
  Routes                = @($Info.InstallShieldStructuralRoutes.RouteId)
  EmbeddedScriptActions = @($Info.SelectedMsiInfo.InstallShieldScriptInfo.EntryPoints)
}

if ($Detail -eq 'Suite') {
  $Suite = if ($Standalone) {
    Invoke-FamilyProofOperation AdvancedUI @{ DestinationPath = (Join-Path $Scratch 'suite') }
  } else {
    Get-InstallShieldAdvancedUiInfo -Path $Info.AdvancedUiInfo.Path -ExtractedPath $Info.ExtractedPath
  }
  $Evidence.Suite = $Suite | Select-Object SuiteId, Namespace, ProductCode, InstallScriptEntryPoints
  $Evidence.SuiteParcels = @($Suite.Packages | Select-Object Id, Type, Architecture)
  if ($Standalone) {
    try {
      $null = Invoke-FamilyProofOperation Selected-Msi
      throw 'A suite was incorrectly reduced to a selected MSI.'
    } catch {
      if ($_.Exception.Message -notlike '*Advanced UI uses a suite catalog*') { throw }
    }
  }
}

if ($Detail -eq 'Script' -or $Detail -eq 'Suite') {
  $ScriptInfo = Invoke-FamilyProofOperation InstallScript
  $Evidence.Script = $ScriptInfo | Select-Object CompiledScriptName, ProjectProductCode, SilentSupport,
  ResponseFileRequirement, InstallEntryPoints
}

if ($Detail -eq 'SelectedMsi') {
  $Selected = if ($Standalone) { Invoke-FamilyProofOperation Selected-Msi } else { Get-InstallShieldMsiInfo -Installer $Info }
  if ($Standalone -and $Selected.Path) { throw 'Selected-Msi returned a deleted temporary file.' }
  $Evidence.Selection = $Selected | Select-Object SelectedMsiPath, SelectionMethod, ProductCode, UpgradeCode,
  DisplayName, DisplayVersion, InstallShieldProjectType, PackageArchitecture
}

if ($Detail -in 'BurnMsi', 'WiseMsi', 'SelectedMsi') {
  $Destination = Join-Path $Scratch 'expanded'
  $Options = @{ DestinationPath = $Destination; CollisionAction = 'Error' }
  switch ($Detail) {
    'BurnMsi' { $Options.Name = 'GrammarlyInstaller_x64.msi' }
    'WiseMsi' { $Options.DestinationPath = "$Destination.msi" }
    'SelectedMsi' { $Options.Name = $Selected.Name }
  }
  $Result = @(Invoke-FamilyProofOperation Expand $Options)
  $Files = if ($Family -eq 'InstallShield') {
    @(Get-ChildItem -LiteralPath $Destination -Recurse -File -Filter '*.msi')
  } else { $Result }
  if ($Files.Count -ne 1) { throw "Expected one extracted MSI, got $($Files.Count)." }
  $Evidence.Payload = @{
    Name   = $Files[0].Name
    Length = $Files[0].Length
    Sha256 = (Get-FileHash -LiteralPath $Files[0].FullName).Hash
  }
  $Msi = Invoke-FamilyProofOperation -Operation Inspect -InputPath $Files[0].FullName -FamilyId msi
  $Evidence.Msi = $Msi | Select-Object ProductCode, UpgradeCode, DisplayName, DisplayVersion, PackageArchitecture
  if ($Family -eq 'Wise' -and $Msi.ProductCode -cne $Info.ProductCode) { throw 'Wise and its embedded MSI have different ProductCodes.' }
  if ($Detail -eq 'SelectedMsi' -and $Msi.ProductCode -cne $Selected.ProductCode) { throw 'InstallShield extracted a different MSI than it selected.' }
}

if ($Standalone) {
  $Leaked = Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge, Burn, Wise, InstallShieldNative
  if ($Leaked) { throw "A native family, worker, or umbrella leaked into the host runspace: $($Leaked.Name -join ', ')." }
  $InstallShield = Get-Module -All -Name InstallShield
  if ($InstallShield -and $InstallShield.Path -cne (Join-Path $HostStage 'Plugins/Installer.InstallShield/Libraries/Installers/InstallShield.psm1')) {
    throw 'The isolated parser replaced the InstallShield module declared by the MSI host.'
  }
}
if (Test-Path -LiteralPath './ReadOnly') { throw 'A native database reader created an unintended copy.' }
$Evidence | ConvertTo-Json -Depth 22 -Compress
