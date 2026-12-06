#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Write an explicit Core runner preset for an isolated replay or measurement.
.PARAMETER Path
  Destination YAML file. Store paths are written relative to this file.
.PARAMETER Store
  Named store directories, supplied in registration order.
.PARAMETER Plugin
  Selected plugin IDs. Core resolves their dependencies.
.PARAMETER Row
  Explicit plugin rows in file order, including any repeated-ID updates.
#>
[CmdletBinding(DefaultParameterSetName = 'Plugin')]
param (
  [Parameter(Mandatory)][string]$Path,
  [Parameter(Mandatory)][Collections.IDictionary]$Store,
  [Parameter(Mandatory, ParameterSetName = 'Plugin')][string[]]$Plugin,
  [Parameter(Mandatory, ParameterSetName = 'Row')][Collections.IDictionary[]]$Row
)

$ErrorActionPreference = 'Stop'
$Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
$Directory = Split-Path -Parent $Destination
$Rows = @(
  foreach ($Name in $Store.Keys) {
    $Root = Get-Item -LiteralPath $Store[$Name]
    if ($Root -isnot [IO.DirectoryInfo]) { throw "Store '$Name' must be a directory." }
    $Relative = [IO.Path]::GetRelativePath($Directory, $Root.FullName)
    if ([IO.Path]::IsPathRooted($Relative)) { throw "Store '$Name' and its preset must share a filesystem root." }
    [ordered]@{ id = $Name; name = 'core:plugin-store'; config = @{ path = $Relative.Replace('\', '/') } }
  }
  if ($PSCmdlet.ParameterSetName -eq 'Row') { $Row }
  else { foreach ($Name in $Plugin) { @{ name = $Name } } }
)
Import-Module powershell-yaml -ErrorAction Stop
$Yaml = ConvertTo-Yaml -Data $Rows
[IO.File]::WriteAllText($Destination, $Yaml)
$Destination
