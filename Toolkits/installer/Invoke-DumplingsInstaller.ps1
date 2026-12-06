#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  List and invoke installer families from a trusted flat toolkit installation.
.PARAMETER StageRoot
  The assembled stage root. Defaults to the directory containing this script.
.PARAMETER Plugin
  Comma-separated installed family plugin IDs. Defaults to included native families.
  Cannot be combined with PresetPath.
.PARAMETER PresetPath
  Trusted Core row preset that selects families from this stage. The stage must include
  a bundled Core host and every provider named by the preset.
.PARAMETER Operation
  List, Detect, or an operation declared by the named family.
.PARAMETER Family
  Family ID or alias. Required for operations other than List and Detect.
.PARAMETER Path
  Local installer file to inspect, probe, or extract without execution.
.PARAMETER OptionsJson
  A JSON object containing family-specific arguments.
#>
[CmdletBinding()]
param (
  [string]$StageRoot = $PSScriptRoot,
  [ValidateNotNullOrEmpty()][string]$Plugin,
  [ValidateNotNullOrEmpty()][string]$PresetPath,
  [ValidateNotNullOrEmpty()][string]$Operation = 'List',
  [ValidateNotNullOrEmpty()][string]$Family,
  [ValidateNotNullOrEmpty()][string]$Path,
  [ValidateNotNullOrEmpty()][string]$OptionsJson
)

$ErrorActionPreference = 'Stop'
$Loaded = $null
$ExitCode = 1
try {
  if ($PresetPath -and $Plugin) { throw 'Specify Plugin or PresetPath, not both.' }
  $Listing = $Operation -eq 'List'
  $Detecting = $Operation -eq 'Detect'
  if ($Listing) {
    if ($Family -or $Path -or $OptionsJson) { throw 'List does not accept Family, Path, or OptionsJson.' }
  } elseif (-not $Path -or (-not $Detecting -and -not $Family)) {
    throw 'Specify Path and, for any operation other than Detect, Family.'
  }

  $Options = @{}
  if ($OptionsJson) {
    $Parsed = ConvertFrom-Json -InputObject $OptionsJson -AsHashtable -NoEnumerate
    if ($Parsed -isnot [Collections.IDictionary]) { throw 'OptionsJson must be a JSON object.' }
    foreach ($Entry in $Parsed.GetEnumerator()) {
      if ($Entry.Key -in 'Path', 'Stream') { throw 'Specify the installer path with Path, not inside OptionsJson.' }
      $Options.Add($Entry.Key, $Entry.Value)
    }
  }

  $Stage = Get-Item -LiteralPath $StageRoot
  if ($Stage -isnot [IO.DirectoryInfo]) { throw 'StageRoot must be a filesystem directory.' }
  Import-Module (Join-Path $Stage.FullName 'PluginLayout.psm1') -Scope Local
  $Layout = Read-DumplingsPluginStore -Path $Stage.FullName
  if ($Layout.Plugins.Keys -cnotcontains 'Installer.Toolkit') { throw 'The stage must include Installer.Toolkit.' }

  if ($PresetPath) {
    Import-Module powershell-yaml -RequiredVersion 0.4.12 -ErrorAction Stop
    $CoreLibraries = Join-Path $Stage.FullName 'Core/Libraries'
    if (!(Test-Path -LiteralPath $CoreLibraries -PathType Container)) { throw 'PresetPath requires an export with IncludeCore.' }
    Import-Module (Join-Path $CoreLibraries 'PluginStore.psm1') -Scope Local -ErrorAction Stop
    $Plan = Get-DumplingsPluginLoadPlan -Path $PresetPath
    if ($Plan.Entries.Id -cnotcontains 'Installer.Toolkit') { throw 'The preset must select Installer.Toolkit or a plugin that requires it.' }
    $ModuleRoot = Join-Path $Stage.FullName 'Plugins'
    foreach ($Entry in $Plan.Entries) {
      $Relative = [IO.Path]::GetRelativePath($ModuleRoot, $Entry.Directory)
      if ([IO.Path]::IsPathRooted($Relative) -or ($Relative -split '[/\\]')[0] -in '.', '..') {
        throw "Preset plugin '$($Entry.Id)' is outside StageRoot."
      }
    }
    $Loaded = . Import-DumplingsPluginLoadPlan -Plan $Plan -PassThru
    $PresetFamilies = @(if ($Loaded.InstallerPresetEnabled) { (InstallerFamilyRegistry\Get-EnabledInstallerFamilyRegistry).Plugins })
    $Families = $Loaded.InstallerPresetEnabled ? $PresetFamilies : @($Loaded.Families)
  } else {
    # Explicit native manifests remain independently callable without a Core host.
    $FamilyRecipes = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    $PresetRecipes = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($Id in $Layout.Order) {
      $Manifest = Join-Path $Stage.FullName "Plugins/$Id/$Id.psd1"
      if (Test-Path -LiteralPath $Manifest -PathType Leaf) {
        $Data = Import-PowerShellDataFile -LiteralPath $Manifest
        if ($Data.PrivateData -is [Collections.IDictionary] -and $Data.PrivateData.Contains('DumplingsInstallerPlugin')) {
          if ($Data.PrivateData.DumplingsInstallerPlugin.Id -cin 'advanced-installer', 'inno', 'nsis', 'qt-installer-framework', 'setup-factory') {
            $null = $PresetRecipes.Add($Id)
          } else {
            $FamilyRecipes.Add($Id, $Manifest)
          }
        }
      }
    }
    $Selected = @(if ($Plugin) {
        foreach ($Id in $Plugin.Split(',').Trim()) {
          if ($Layout.Plugins.Keys -cnotcontains $Id) { throw "Plugin '$Id' is not installed in this stage." }
          if ($PresetRecipes.Contains($Id)) { throw "Select '$Id' in a preset passed to PresetPath, not with Plugin." }
          if (!$FamilyRecipes.ContainsKey($Id)) { throw "Installed plugin '$Id' has no standalone installer family manifest." }
          $Id
        }
      } else { $FamilyRecipes.Keys })
    if (!$Selected.Count) { throw 'No installer family registrations were found. Optional GPL families require PresetPath.' }

    $Roots = @('Installer.Toolkit') + $Selected
    $Order = @(Get-DumplingsPluginOrder -Definition $Layout.Plugins -Plugin $Roots)
    $Backends = @{}
    foreach ($Id in $Order) {
      if (!$FamilyRecipes.ContainsKey($Id)) { continue }
      # Alternative backends have the same family identity and cannot share a registry.
      $Backend = $Id -replace '\.InProcess$'
      if ($Backends.ContainsKey($Backend)) {
        throw "Duplicate installer backends '$($Backends[$Backend])' and '$Id'. Select one backend per family, including dependencies."
      }
      $Backends.Add($Backend, $Id)
    }

    . (Join-Path $Stage.FullName 'Import-Plugins.ps1') -Plugin $Roots
    $Families = @(foreach ($Id in $Order) {
        if ($FamilyRecipes.ContainsKey($Id) -and $FamilyRecipes[$Id]) {
          InstallerFamilyRegistry\Import-InstallerFamilyPlugin -Path $FamilyRecipes[$Id]
        }
      })
  }
  if (!$Families.Count) { throw 'The selected plugins did not register any installer families.' }
  $Registry = InstallerFamilyRegistry\New-InstallerFamilyRegistry -Plugin $Families
  $ExitCode = 0
  if ($Listing) {
    $Result = @{ Families = @(foreach ($Entry in ($Registry.Plugins | Sort-Object Id)) {
          [ordered]@{
            Id            = $Entry.Id
            Aliases       = @($Entry.Aliases | Sort-Object)
            Operations    = @('Detect') + @($Entry.Operations.Keys | Sort-Object) + @(if ($Entry.PartialInspection) { 'InspectPartial' })
            PartialFields = $Entry.PartialInspection ? [string[]]$Entry.PartialInspection.Fields : [string[]]@()
          }
        })
    }
  } else {
    $Arguments = @{ Registry = $Registry; Path = $Path; Operation = $Operation; Options = $Options }
    if ($Family) {
      if (!$Registry.ByName.ContainsKey($Family)) { throw "Unknown installer family '$Family'." }
      $Entry = $Registry.ByName[$Family]
      if (!$Detecting -and !$Entry.Operations.Contains($Operation) -and !($Operation -eq 'InspectPartial' -and $Entry.PartialInspection)) {
        throw "Family '$($Entry.Id)' does not support operation '$Operation'."
      }
      $Arguments.Family = $Family
    }
    if ($Operation -eq 'Expand') {
      if ($Options.DestinationPath -isnot [string] -or [string]::IsNullOrWhiteSpace($Options.DestinationPath)) {
        throw 'Expand requires DestinationPath in OptionsJson.'
      }
      if ($Options.CollisionAction -eq 'Prompt') { throw 'Expand does not accept interactive collision handling.' }
      if (!$Options.CollisionAction) { $Options.CollisionAction = 'Rename' }
    }

    $Result = InstallerFamilyRegistry\Invoke-InstallerFamilyOperation @Arguments
    if ($Operation -eq 'InspectPartial') {
      if ($Result.DiagnosticKind -or $Result.Result.Status -cne 'Complete') { $ExitCode = 2 }
    } elseif ($Result.Applicability -ne 'match' -or $Result.DiagnosticKind) { $ExitCode = 2 }
    if ($Operation -eq 'Expand' -and !$ExitCode) {
      $Result.Result = @(foreach ($Item in $Result.Result) {
          if ($Item -is [IO.FileSystemInfo]) { $Item.FullName } else { $Item }
        })
    }
  }
  $Json = ConvertTo-Json -InputObject $Result -Depth 100 -Compress -WarningAction Stop
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  $ExitCode = 1
} finally {
  try {
    if ($Loaded.InstallerPresetEnabled) { InstallerFamilyRegistry\Disable-InstallerParserPreset }
    elseif ($Loaded.Runtime) { $Loaded.Runtime.Dispose() }
  } catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    $ExitCode = 1
  }
}
if ($ExitCode -ne 1) { [Console]::Out.WriteLine($Json) }
exit $ExitCode
