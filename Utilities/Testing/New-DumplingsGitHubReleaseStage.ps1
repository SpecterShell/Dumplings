#Requires -Version 7.4
<#
.SYNOPSIS
  Export GitHub Releases commands and their declared dependencies.
.PARAMETER Destination
  A new filesystem directory outside the live Modules tree. Existing paths are never overwritten.
.OUTPUTS
  The standalone store containing Plugins. The caller owns it.
#>
[CmdletBinding()]
[OutputType([IO.DirectoryInfo])]
param ([Parameter(Mandatory)][string]$Destination)

& (Join-Path $PSScriptRoot 'New-DumplingsPluginStage.ps1') -Destination $Destination -Plugin 'Source.GitHubRelease'
