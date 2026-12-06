# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return }

if (-not ('CodebergReleaseFixtureHandler' -as [type])) {
  Add-Type -Path (Join-Path $PSScriptRoot 'CodebergReleaseFixtureHandler.cs')
}
$handler = [CodebergReleaseFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['CodebergReleaseFixtureHandler'] = $handler
$Context['HttpClient'] = [Net.Http.HttpClient]::new($handler)
