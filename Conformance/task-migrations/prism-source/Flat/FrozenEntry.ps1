#Requires -Version 7.4
param ($Context)

# The frozen script predates the explicit Context parameter and source binding.
$client = (Get-Command Invoke-GitHubApi -ErrorAction Stop).Module
& $client {
  param ($this, $Script)
  & $Script
} $Context (Join-Path $PSScriptRoot 'Frozen.ps1')
