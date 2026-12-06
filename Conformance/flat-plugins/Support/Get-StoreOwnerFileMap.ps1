#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [Parameter(Mandatory)][string]$Owner,
  [switch]$IncludeDevelopment
)

foreach ($File in Get-ChildItem -LiteralPath $Owner -File -Recurse -Force | Sort-Object FullName) {
  $Relative = [IO.Path]::GetRelativePath($Owner, $File.FullName).Replace('\', '/')
  if (!$IncludeDevelopment -and $Relative -cmatch '\A(?:Tests|Tools)/') { continue }
  '{0} {1}' -f $Relative, (Get-FileHash -LiteralPath $File.FullName).Hash
}
