#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [Parameter(Mandatory)][string]$Manifest,
  [Parameter(Mandatory)][string]$PackageRoot
)

$Id = [IO.Path]::GetFileNameWithoutExtension($Manifest)
$Owner = Join-Path $PackageRoot "Plugins/$Id"
$Spec = Import-PowerShellDataFile -LiteralPath (Join-Path $Owner "$Id.psd1") -ErrorAction Stop
$Sources = @{}
foreach ($File in Get-ChildItem -LiteralPath $Owner -File -Recurse) {
  $Relative = [IO.Path]::GetRelativePath($Owner, $File.FullName).Replace('\', '/')
  $Sources[$Relative] = $File.FullName
}
foreach ($Import in $Spec.PrivateData.NativeParser.Imports) {
  $Sources[$Import] = (Get-Item -LiteralPath (Join-Path $Owner $Import) -ErrorAction Stop).FullName
}
$Sources
