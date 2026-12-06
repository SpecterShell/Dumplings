# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
$original = Join-Path $PSScriptRoot 'OriginalRunnerStarting.ps1'
if (!$fixture.provider) { return & $original -Context $Context }

Add-Type -Path (Join-Path $PSScriptRoot 'GiteeReleaseFixtureHandler.cs')
$handler = [GiteeReleaseFixtureHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['GiteeReleaseFixtureHandler'] = $handler
$Modules = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$CredentialModule = Import-Module (Join-Path $Modules 'Credentials.Token/Credentials.Token.psm1') -Scope Local -PassThru -ErrorAction Stop
$Credential = & $CredentialModule.ExportedCommands['New-DumplingsTokenCredential'] -Token ([Net.NetworkCredential]::new('', 'offline-gitee-test-token').SecurePassword)
$Context.Scope.Own($Credential)
$Context.Registry.Register('credential.token', 'fixture.gitee', $Credential)
& $original -Context $Context -HttpClient ([Net.Http.HttpClient]::new($handler)) -CredentialProviderId 'fixture.gitee'
