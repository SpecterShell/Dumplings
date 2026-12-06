# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return }

if (-not ('GiteeReleaseFixtureHandler' -as [type])) {
  Add-Type -Path (Join-Path $PSScriptRoot 'GiteeReleaseFixtureHandler.cs')
}
$handler = [GiteeReleaseFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['GiteeReleaseFixtureHandler'] = $handler
$Modules = $Context.Preference['ReplayModuleRoot']
$CredentialModule = Import-Module (Join-Path $Modules 'Credentials.Token/Credentials.Token.psm1') -Scope Local -PassThru -ErrorAction Stop
$Credential = & $CredentialModule.ExportedCommands['New-DumplingsTokenCredential'] -Token ([Net.NetworkCredential]::new('', 'offline-gitee-test-token').SecurePassword)
$Context.Scope.Own($Credential)
$Context.Registry.Register('credential.token', 'fixture.gitee', $Credential)
$Context['HttpClient'] = [Net.Http.HttpClient]::new($handler)
$Context['CredentialProviderId'] = 'fixture.gitee'
