# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$binding = $Context.SourceBinding
$reader = Join-Path $Context.ModulePath 'Source.ElectronBuilder/Read.ps1'
if (!$binding -or $binding.ScriptPath -cne $reader -or
  $binding.Options['Uri'] -cne $Global:DryRunFixture.source -or
  $binding.Services['http'] -isnot [Net.Http.HttpClient]) {
  throw 'Core did not bind the staged electron-builder source and its typed HTTP service.'
}
