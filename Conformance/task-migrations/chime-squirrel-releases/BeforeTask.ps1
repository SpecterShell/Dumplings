# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$checkout = $Context.Preference['ReplayMode'] -eq 'checkout'
if ($checkout -ne [bool](Get-Module -All -Name PackageModule)) { throw 'Unexpected PackageModule bootstrap state.' }
$binding = $Context.SourceBinding
if ($Global:DryRunFixture.provider) {
  $owner = if ($checkout) { 'Dumplings.Plugins/Plugins/Source.SquirrelReleases' } else { 'Source.SquirrelReleases' }
  if (!$binding -or $binding.ScriptPath -ne (Join-Path $Context.ModulePath "$owner/Read.ps1") -or
    $binding.Options['Uri'] -cne $Global:DryRunFixture.source -or $binding.Services['http'] -isnot [Net.Http.HttpClient]) {
    throw 'Core did not bind Chime to the expected Squirrel RELEASES reader.'
  }
} elseif ($binding) { throw 'The frozen task unexpectedly has a source binding.' }
