# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return }

if (-not ('SquirrelReleasesFixtureHandler' -as [type])) {
  Add-Type -Path (Join-Path $PSScriptRoot 'SquirrelReleasesFixtureHandler.cs')
}
$handler = [SquirrelReleasesFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['SquirrelReleasesFixtureHandler'] = $handler
$Context['HttpClient'] = [Net.Http.HttpClient]::new($handler)
