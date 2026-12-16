# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (Get-Module -All -Name PackageModule) { throw 'Unexpected PackageModule bootstrap state.' }
$binding = $Context.SourceBinding
if ($Global:DryRunFixture.provider) {
  $expectedReader = [IO.Path]::GetFullPath((Join-Path $Context.Preference['ReplayModuleRoot'] 'Source.GitLabRelease' 'Libraries' 'Read-GitLabRelease.ps1'))
  if (!$binding -or [IO.Path]::GetFullPath($binding.ScriptPath) -ne $expectedReader -or
    $binding.Options['ProjectId'] -ne $Global:DryRunFixture.project -or $binding.Services['http'] -isnot [Net.Http.HttpClient]) {
    throw 'Core did not bind Graphviz to the expected GitLab release reader.'
  }
} elseif ($binding) { throw 'The frozen task unexpectedly has a source binding.' }
