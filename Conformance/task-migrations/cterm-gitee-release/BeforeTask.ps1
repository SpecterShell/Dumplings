# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (Get-Module -All -Name PackageModule) { throw 'Unexpected PackageModule bootstrap state.' }
$binding = $Context.SourceBinding
if ($Global:DryRunFixture.provider) {
  $expectedReader = [IO.Path]::GetFullPath((Join-Path $Context.Preference['ReplayModuleRoot'] 'Source.GiteeRelease' 'Libraries' 'Read-GiteeRelease.ps1'))
  if (!$binding -or [IO.Path]::GetFullPath($binding.ScriptPath) -ne $expectedReader -or
    $binding.Options['Repository'] -cne $Global:DryRunFixture.repository -or $binding.Services['http'] -isnot [Net.Http.HttpClient] -or
    !$binding.Services['credential.token'].PSObject.Methods['GetToken']) {
    throw 'Core did not bind CTerm to the expected Gitee release reader.'
  }
} elseif ($binding) { throw 'The frozen task unexpectedly has a source binding.' }
