#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param ([Parameter(Mandatory)][string]$Stage)

$ErrorActionPreference = 'Stop'
$Stage = (Resolve-Path -LiteralPath $Stage).Path
$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../../Sandbox/Evidence/nsis-native-experiments/file-facts'))
$Relative = [IO.Path]::GetRelativePath($Root, $Stage)
if ([IO.Path]::IsPathRooted($Relative) -or $Relative -match '^\.\.(?:[\\/]|$)' -or $Relative -eq '.') {
  throw 'Only an exported file-facts experiment stage can be edited.'
}

function Edit-StageText ([string]$Text, [string]$Before, [string]$After) {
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
$Original = [IO.File]::ReadAllText($Simulator)
$Eol = $Original.Contains("`r`n") ? "`r`n" : "`n"
$Text = $Original.ReplaceLineEndings("`n")
$Text = Edit-StageText $Text @'
  $Record = [pscustomobject]@{
    Path              = $NormalizedPath
    Exists            = $Exists
    IsDirectory       = $IsDirectory
    Content           = $Content
    FileVersion       = $FileVersion
    ProductVersion    = $ProductVersion
    LastWriteTimeHigh = $LastWriteTimeHigh
    LastWriteTimeLow  = $LastWriteTimeLow
  }
'@ @'
  $Record = if ($null -eq $Content) {
    if (-not $Script:NSISBranchCopyLoaded) { Import-NSISBranchCopy }
    [Dumplings.InstallerParsers.NSIS.NsisFileFact]::new($NormalizedPath, $Exists, $IsDirectory, $FileVersion, $ProductVersion, $LastWriteTimeHigh, $LastWriteTimeLow)
  } else {
    [pscustomobject]@{
      Path              = $NormalizedPath
      Exists            = $Exists
      IsDirectory       = $IsDirectory
      Content           = $Content
      FileVersion       = $FileVersion
      ProductVersion    = $ProductVersion
      LastWriteTimeHigh = $LastWriteTimeHigh
      LastWriteTimeLow  = $LastWriteTimeLow
    }
  }
'@
$Text = Edit-StageText $Text @'
  $null = Import-InstallerManagedSource -Path $SourcePath -TypeName 'Dumplings.InstallerParsers.NSIS.NsisBranchCopy'
'@ @'
  $FactPath = Join-Path $PSScriptRoot '../../Source/Managed/NSIS/NsisFileFact.cs'
  $null = Import-InstallerManagedSource -Path @($SourcePath, $FactPath) -TypeName 'Dumplings.InstallerParsers.NSIS.NsisBranchCopy'
'@
$Text = Edit-StageText $Text @'
  if ($Left -is [pscustomobject] -and $Right -is [pscustomobject]) {
'@ @'
  if (($Left -is [pscustomobject] -or ($Script:NSISBranchCopyLoaded -and $Left -is [Dumplings.InstallerParsers.NSIS.NsisFileFact])) -and
      ($Right -is [pscustomobject] -or ($Script:NSISBranchCopyLoaded -and $Right -is [Dumplings.InstallerParsers.NSIS.NsisFileFact]))) {
'@
$Errors = $null
$null = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$Errors)
if ($Errors) { throw "Invalid staged source: $Errors" }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'NsisFileFact.cs') -Destination (Join-Path $Owner 'Source/Managed/NSIS')
[IO.File]::WriteAllText($Simulator, $Text.ReplaceLineEndings($Eol))
