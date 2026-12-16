# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return }

if (-not ('TauriUpdaterFixtureHandler' -as [type])) {
  Add-Type -Path (Join-Path $PSScriptRoot 'TauriUpdaterFixtureHandler.cs')
}
$handler = [TauriUpdaterFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['TauriUpdaterFixtureHandler'] = $handler
$Context['HttpClient'] = [Net.Http.HttpClient]::new($handler)
