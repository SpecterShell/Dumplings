#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param ([Parameter(Mandatory)][string]$Stage)

$ErrorActionPreference = 'Stop'
$Stage = (Resolve-Path -LiteralPath $Stage).Path
$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../../Sandbox/Evidence/nsis-native-experiments/registry-cow'))
$RelativeStage = [IO.Path]::GetRelativePath($Root, $Stage)
if ([IO.Path]::IsPathRooted($RelativeStage) -or $RelativeStage -match '^\.\.(?:[\\/]|$)' -or $RelativeStage -eq '.') {
  throw 'Only an exported registry experiment stage can be edited.'
}

function Replace-One ([string]$Text, [string]$Before, [string]$After) {
  $Before = $Before.ReplaceLineEndings("`n")
  $After = $After.ReplaceLineEndings("`n")
  $At = $Text.IndexOf($Before, [StringComparison]::Ordinal)
  if ($At -lt 0 -or $At -ne $Text.LastIndexOf($Before, [StringComparison]::Ordinal)) {
    throw "Expected one stage anchor: $Before"
  }
  $Text.Remove($At, $Before.Length).Insert($At, $After)
}

$Owner = Join-Path $Stage 'Plugins/Installer.NSIS.InProcess'
$Simulator = Join-Path $Owner 'Libraries/Installers/NSISSimulation.psm1'
$Assets = Join-Path $Owner 'Source/Managed/NSIS'
$BranchCopy = Join-Path $Assets 'NsisBranchCopy.cs'
$Text = [IO.File]::ReadAllText($Simulator).ReplaceLineEndings("`n")
$Compiler = '  $null = Import-InstallerManagedSource -Path $SourcePath -TypeName ''Dumplings.InstallerParsers.NSIS.NsisBranchCopy'''
$Text = Replace-One $Text $Compiler @'
  $CowPath = Join-Path $PSScriptRoot '../../Source/Managed/NSIS/RegistryCow.cs'
  $null = Import-InstallerManagedSource -Path @($SourcePath, $CowPath) -TypeName 'Dumplings.InstallerParsers.NSIS.NsisBranchCopy'
'@
$Text = Replace-One $Text 'function Copy-NSISBranchValue {' ("Import-NSISBranchCopy`n`n" + 'function Copy-NSISBranchValue {')
$Text = Replace-One $Text '::CopyExecutionState($State)' '::CopyExecutionState($State, $Script:NSIS_OPCODE_ENUM_REG)'
$Text = Replace-One $Text '  if (-not $State.Registry.ContainsKey($Root)) { $State.Registry[$Root] = @{} }' @'
  [Dumplings.InstallerParsers.NSIS.RegistryCow]::BeforeSet($State, $Root, $Key)
  if (-not $State.Registry.ContainsKey($Root)) { $State.Registry[$Root] = @{} }
'@
$Text = Replace-One $Text '  if ([string]::IsNullOrEmpty($Name)) {' @'
  [Dumplings.InstallerParsers.NSIS.RegistryCow]::BeforeRemove($State, $Root, $Key, $Name)
  if ([string]::IsNullOrEmpty($Name)) {
'@
$Text = Replace-One $Text @'
      if (-not $State.Registry.ContainsKey($Target.Root)) { $State.Registry[$Target.Root] = @{} }
      $Existed = $State.Registry[$Target.Root].ContainsKey($Target.Key)
      if (-not $Existed) { $State.Registry[$Target.Root][$Target.Key] = @{} }
'@ @'
      $Existed = $State.Registry.ContainsKey($Target.Root) -and $State.Registry[$Target.Root].ContainsKey($Target.Key)
      if (-not $Existed) {
        [Dumplings.InstallerParsers.NSIS.RegistryCow]::BeforeCreate($State, $Target.Root, $Target.Key)
        if (-not $State.Registry.ContainsKey($Target.Root)) { $State.Registry[$Target.Root] = @{} }
        $State.Registry[$Target.Root][$Target.Key] = @{}
      }
'@
$Text = Replace-One $Text '  $State.Registry.Clear()' @'
  [Dumplings.InstallerParsers.NSIS.RegistryCow]::BeforeClear($State)
  $State.Registry.Clear()
'@
$Text = Replace-One $Text '  if ($Index -lt 0 -or -not $State.Registry.ContainsKey($Root)) { return '''' }' @'
  [Dumplings.InstallerParsers.NSIS.RegistryCow]::BeforeEnumerate()
  if ($Index -lt 0 -or -not $State.Registry.ContainsKey($Root)) { return '' }
'@
$Text = Replace-One $Text '  $Target.Registry = Get-NSISCommonBranchDictionary -Dictionary ([Collections.IDictionary[]]@($State.Registry))' @'
  $Target.Registry = Get-NSISCommonBranchDictionary -Dictionary ([Collections.IDictionary[]]@($State.Registry))
  [Dumplings.InstallerParsers.NSIS.RegistryCow]::AfterMerge()
'@
$Code = [IO.File]::ReadAllText($BranchCopy).ReplaceLineEndings("`n")
$Code = Replace-One $Code 'CopyExecutionState(PSObject state) => CopyRecord(state, true);' 'CopyExecutionState(PSObject state, int enumOpcode) => CopyRecord(state, true, enumOpcode);'
$Code = Replace-One $Code 'CopyRecord(PSObject record, bool isState)' 'CopyRecord(PSObject record, bool isState, int enumOpcode = 0)'
$Code = Replace-One $Code @'
                copy.Properties.Add(new PSNoteProperty(property.Name,
                    isState && IsSharedStateProperty(property.Name) ? value : CopyValue(value)));
'@ @'
                var share = isState && (IsSharedStateProperty(property.Name) ||
                    (property.Name == "Registry" && RegistryCow.ShouldShare(record, value, enumOpcode)));
                copy.Properties.Add(new PSNoteProperty(property.Name, share ? value : CopyValue(value)));
'@
$Errors = $null
$null = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$Errors)
if ($Errors) { throw "Invalid staged source: $Errors" }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'RegistryCow.cs') -Destination $Assets
[IO.File]::WriteAllText($Simulator, $Text.ReplaceLineEndings("`r`n"))
[IO.File]::WriteAllText($BranchCopy, $Code.ReplaceLineEndings("`r`n"))
