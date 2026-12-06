#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param ([Parameter(Mandatory)][string]$Stage)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Stage 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerDiagnostics.psm1')
Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSIS.psm1')
$Simulation = Get-Module -All -Name NSISSimulation
& $Simulation {
  $State = [pscustomobject]@{}
  $Path = 'C:\Fixture\file.exe'
  $Fact = Set-NSISVirtualFileRecord -State $State -Path $Path -FileVersion '1.2.3.4' -LastWriteTimeLow ([uint32]::MaxValue)
  $Legacy = [pscustomobject]@{
    Path = $Path; Exists = $true; IsDirectory = $false; Content = $null
    FileVersion = '1.2.3.4'; ProductVersion = ''; LastWriteTimeHigh = [uint32]0; LastWriteTimeLow = [uint32]::MaxValue
  }
  if ($Fact.GetType().Name -cne 'NsisFileFact' -or !$Fact.GetType().IsSealed -or @($Fact.PSObject.Properties | Where-Object IsSettable).Count) {
    throw 'Expected a sealed fact with no writable properties.'
  }
  if (($Fact | ConvertTo-Json -Compress) -cne ($Legacy | ConvertTo-Json -Compress) -or
    $Fact.LastWriteTimeLow -isnot [uint32] -or $Fact.Exists -isnot [bool]) { throw 'File fact shape differs.' }
  if (!(Test-NSISBranchValueEqual $Fact $Legacy) -or !(Test-NSISBranchValueEqual $Legacy $Fact)) { throw 'Mixed shapes do not agree.' }
  $Other = Set-NSISVirtualFileRecord -State ([pscustomobject]@{}) -Path $Path -FileVersion '1.2.3.4' -LastWriteTimeLow ([uint32]::MaxValue)
  if ([object]::ReferenceEquals($Fact, $Other) -or !(Test-NSISBranchValueEqual $Fact $Other)) { throw 'Distinct typed facts do not compare structurally.' }
  $Legacy.Exists = $false
  if ((Test-NSISBranchValueEqual $Fact $Legacy) -or (Test-NSISBranchValueEqual $Legacy $Fact)) { throw 'Mixed shapes hid a difference.' }

  $Payload = [Collections.Generic.List[byte]]::new()
  $Payload.Add(42)
  $ContentPath = 'C:\Fixture\content.bin'
  $Record = Set-NSISVirtualFileRecord -State $State -Path $ContentPath -Content $Payload
  $Left = Copy-NSISExecutionState -State $State
  $Right = Copy-NSISExecutionState -State $State
  if ([object]::ReferenceEquals($Left.FileSystem, $Right.FileSystem) -or
    ![object]::ReferenceEquals($Left.FileSystem[$Path], $Right.FileSystem[$Path])) { throw 'Branch sharing boundaries are wrong.' }

  $Left.FileSystem[$ContentPath].Content.Add(17)
  if ($Record -isnot [pscustomobject] -or [object]::ReferenceEquals($Left.FileSystem[$ContentPath], $Record) -or
    $Right.FileSystem[$ContentPath].Content.Count -ne 1 -or $Record.Content.Count -ne 1) { throw 'Mutable content crossed branches.' }
  $null = Set-NSISVirtualFileRecord -State $Left -Path $Path -Exists $false
  if ($Left.FileSystem[$Path].Exists -or !$Right.FileSystem[$Path].Exists -or !$State.FileSystem[$Path].Exists) { throw 'A replacement changed a sibling fact.' }
  'File fact shape, structural equality, shared identity and mutable branch isolation passed.'
}
