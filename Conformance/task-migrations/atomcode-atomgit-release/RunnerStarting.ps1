# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return }

if (-not ('GitLabReleaseFixtureHandler' -as [type])) {
  Add-Type -Path (Join-Path $PSScriptRoot 'GitLabReleaseFixtureHandler.cs')
}
$handler = [GitLabReleaseFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['AtomGitReleaseFixtureHandler'] = $handler
$Context['HttpClient'] = [Net.Http.HttpClient]::new($handler)
