#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Export selected owners using the same descriptor and paths as the checkout.
.PARAMETER Destination
  A new directory outside the live plugin stores.
.PARAMETER Plugin
  Selected plugin IDs, whose dependency closure is copied once.
.PARAMETER IncludeCore
  Include the current Core host for clients that need runtime service commands.
.PARAMETER IncludeDevelopment
  Include owner tests and maintenance tools.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Destination,
  [Parameter(Mandatory)][string[]]$Plugin,
  [switch]$IncludeCore,
  [switch]$IncludeDevelopment
)

$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $Root 'Core/Libraries/PluginStore.psm1') -Scope Local -ErrorAction Stop
Export-DumplingsPluginStore -StorePath (Join-Path $Root 'Modules/Dumplings.Plugins') -Plugin $Plugin -DestinationPath $Destination -IncludeCore:$IncludeCore -IncludeDevelopment:$IncludeDevelopment
