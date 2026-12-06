# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$binding = $Context.SourceBinding
$reader = [IO.Path]::GetFullPath((Join-Path $Context.Preference['ReplayModuleRoot'] 'Source.ElectronBuilder' 'Libraries' 'Read-ElectronBuilder.ps1'))
if (!$binding -or [IO.Path]::GetFullPath($binding.ScriptPath) -cne $reader -or
  $binding.Options['Uri'] -cne $Global:DryRunFixture.source -or
  $binding.Services['http'] -isnot [Net.Http.HttpClient]) {
  throw 'Core did not bind the staged electron-builder source and its typed HTTP service.'
}
