#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$Global:DryRunFixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
$Global:DryRunIo = [Collections.Generic.List[string]]::new()
$moduleRoot = [IO.Path]::GetFullPath($Context.Preference['ReplayModuleRoot']) + [IO.Path]::DirectorySeparatorChar
$commands = @('Complete-DumplingsTaskUpdate', 'Send-WinGetManifest', 'Update-WinGetManifest', 'Test-WinGetManifest') + $Global:DryRunFixture.commands
foreach ($name in $commands) {
  $path = (Get-Command -Name $name -ErrorAction Stop).Module.Path
  if (!$path -or !$path.StartsWith($moduleRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Unexpected owner for ${name}: $path"
  }
}
if ($Context.Preference['ReplayMode'] -eq 'staged' -and (Get-Module -All -Name PackageModule)) {
  throw 'Relocated replay loaded the checkout umbrella.'
}

function Set-ReplayDouble ($Export, $Name, [scriptblock]$Implementation) {
  & (Get-Command -Name $Export -ErrorAction Stop).Module {
    param ($Name, $Implementation)
    Set-Item -Path "Function:script:$Name" -Value $Implementation
  } $Name $Implementation
}

Set-ReplayDouble Update-WinGetManifest Get-Date { [datetime]'2026-01-15' }
Set-ReplayDouble Register-PackageTaskCachedInstallerSignature Get-InstallerSignatureObservation {
  [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
}
Set-ReplayDouble Send-WinGetManifest Get-WinGetGitHubApiTokenUser { @{ login = 'offline' } }
Set-ReplayDouble Send-WinGetManifest Get-WinGetGitHubBranch { throw 'The dry run must use local reference manifests.' }
. (Join-Path $PSScriptRoot 'Configure.ps1')
