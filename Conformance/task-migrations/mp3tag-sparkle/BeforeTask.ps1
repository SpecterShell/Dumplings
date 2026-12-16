# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (Get-Module -All -Name PackageModule) { throw 'Unexpected PackageModule bootstrap state.' }

$binding = $Context.SourceBinding
if ($Global:DryRunFixture.provider) {
  $expectedReader = [IO.Path]::GetFullPath((Join-Path $Context.Preference['ReplayModuleRoot'] 'Source.Sparkle' 'Libraries' 'Read-Sparkle.ps1'))
  if (!$binding -or [IO.Path]::GetFullPath($binding.ScriptPath) -ne $expectedReader -or
    $binding.Services['http'] -isnot [Net.Http.HttpClient] -or
    ![object]::ReferenceEquals($binding, $Global:DumplingsSessionStorage['SourceBinding'])) {
    throw 'Core did not bind the real Sparkle reader in the task runspace.'
  }
} elseif ($binding) { throw 'The legacy task unexpectedly has a source binding.' }
