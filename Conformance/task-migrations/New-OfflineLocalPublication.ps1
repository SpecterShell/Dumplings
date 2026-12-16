#Requires -Version 7.6
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Build an offline local-reader WinGet.Publication service object for Conformance replays.
#>
param (
  [Parameter(Mandatory)][string]$RepoPath,
  [string]$Id = 'offline-pub',
  [string]$ManifestPath = 'manifests',
  [string]$Branch = 'master'
)

$ErrorActionPreference = 'Stop'
$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if (-not (Get-Command -Name Register-DumplingsTaskDeliveryProvider -ErrorAction Ignore)) {
  $null = . (Join-Path $RepoRoot 'Utilities/Testing/Import-DumplingsTestPlugins.ps1') -Plugin Task.Package
}
$PubPluginRoot = Join-Path $RepoRoot 'Modules/Dumplings.Plugins/Plugins/WinGet.Publication'
$PubManifest = Import-PowerShellDataFile -LiteralPath (Join-Path $PubPluginRoot 'Plugin.psd1')
if (-not (Get-Module -Name WinGet.Publication) -or -not (Get-DumplingsTaskDeliveryProvider -Kind 'Publication')) {
  foreach ($RelMod in @($PubManifest.Modules)) {
    $null = Import-Module (Join-Path $PubPluginRoot $RelMod) -Global -ErrorAction Stop
  }
}
$LocalRepoMod = Get-Module -Name WinGetLocalManifestRepository
if (-not $LocalRepoMod) {
  $LocalRepoMod = Import-Module (Join-Path $RepoRoot 'Modules/Dumplings.Plugins/Plugins/WinGet.Repository.Local/Libraries/WinGet/WinGetLocalManifestRepository.psm1') -Global -PassThru -ErrorAction Stop
}
$ResolvedRepoPath = [IO.Path]::GetFullPath($RepoPath, $PWD.ProviderPath)
$Reader = & $LocalRepoMod {
  param($Cfg, $Base)
  [WinGetLocalRepositoryReader]::new($Cfg, $Base)
} @{ Path = $ResolvedRepoPath; ManifestPath = $ManifestPath } $ResolvedRepoPath

$Desc = @{
  Kind         = 'GitHub'
  Owner        = 'offline'
  Repository   = 'winget-pkgs'
  RepositoryId = 1
  ManifestPath = $ManifestPath
}
$Writer = [pscustomobject]@{}
$Writer | Add-Member -MemberType ScriptMethod -Name GetDescriptor -Value { $Desc.Clone() }.GetNewClosure() -Force
$Writer | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value { $Desc.Clone() }.GetNewClosure() -Force
$Writer | Add-Member -MemberType ScriptMethod -Name GetHead -Value { param($Ref) @{ Sha = '1' * 40; TreeSha = '2' * 40 } } -Force
$Writer | Add-Member -MemberType ScriptMethod -Name ReadManifestsAt -Value {
  param([string]$PackageIdentifier, [string]$PackageVersion, [string]$Revision)
  $Reader.ReadManifests($PackageIdentifier, $PackageVersion)
}.GetNewClosure() -Force
$Writer | Add-Member -MemberType ScriptMethod -Name GetVersionsAt -Value {
  param([string]$PackageIdentifier, [string]$Revision)
  $Reader.GetVersions($PackageIdentifier)
}.GetNewClosure() -Force
$Writer | Add-Member -MemberType ScriptMethod -Name ReadVersionFiles -Value {
  param([string]$PackageIdentifier, [string]$PackageVersion, [string]$Revision)
  $Res = $Reader.ReadManifests($PackageIdentifier, $PackageVersion)
  if ($Res.Status -cne 'Found') { return [string[]]@() }
  $Dir = Get-WinGetGitHubPackagePath -PackageIdentifier $PackageIdentifier -PackageVersion $PackageVersion -RootPath $ManifestPath
  $Paths = [Collections.Generic.List[string]]::new()
  $Paths.Add("$Dir/$PackageIdentifier.yaml")
  if ($Res.Documents.Installer) { $Paths.Add("$Dir/$PackageIdentifier.installer.yaml") }
  foreach ($Loc in $Res.Documents.Locale.get_Keys()) { $Paths.Add("$Dir/$PackageIdentifier.locale.$Loc.yaml") }
  return [string[]]$Paths.ToArray()
}.GetNewClosure() -Force

[pscustomobject]@{
  Id           = $Id
  ManifestPath = $ManifestPath
  Reader       = $Reader
  Writer       = $Writer
  PullRequest  = $null
  Config       = [ordered]@{ Mode = 'Commit'; Branch = $Branch }
}
