# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$checkout = $Context.Preference['ReplayMode'] -eq 'checkout'
$umbrella = [bool](Get-Module -All -Name PackageModule)
if ($checkout -ne $umbrella) { throw 'Unexpected PackageModule bootstrap state.' }

$binding = $Context.SourceBinding
if ($Global:DryRunFixture.provider) {
  $owner = if ($checkout) { 'Dumplings.Plugins/Plugins/Source.Sparkle' } else { 'Source.Sparkle' }
  if (!$binding -or $binding.ScriptPath -ne (Join-Path $Context.ModulePath "$owner/Read.ps1") -or
    $binding.Services['http'] -isnot [Net.Http.HttpClient] -or
    ![object]::ReferenceEquals($binding, $Global:DumplingsSessionStorage['SourceBinding'])) {
    throw 'Core did not bind the real Sparkle reader in the task runspace.'
  }
} elseif ($binding) { throw 'The legacy task unexpectedly has a source binding.' }
