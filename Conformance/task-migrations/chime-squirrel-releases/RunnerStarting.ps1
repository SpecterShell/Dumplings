# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
$original = Join-Path $PSScriptRoot 'OriginalRunnerStarting.ps1'
if (!$fixture.provider) { return & $original -Context $Context }

Add-Type -Path (Join-Path $PSScriptRoot 'SquirrelReleasesFixtureHandler.cs')
$handler = [SquirrelReleasesFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['SquirrelReleasesFixtureHandler'] = $handler
& $original -Context $Context -HttpClient ([Net.Http.HttpClient]::new($handler))
