#Requires -Version 7.4
# SPDX-License-Identifier: MIT
[CmdletBinding()]
param ([Parameter(Mandatory)][string]$OutputPath)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").Path
$plugins = Join-Path $repo 'Modules/Dumplings.Plugins/Plugins'
$module = Join-Path $plugins 'Data.YamlSchema/Libraries/Data/YamlSchema.psm1'
Import-Module $module -ErrorAction Stop
if ((Get-Command Get-YamlSchemaValidationResult).Module.Path -cne (Resolve-Path -LiteralPath $module).Path) {
  throw 'The expected PowerShell schema engine was not loaded.'
}

$rawSchema = Get-Content -LiteralPath "$plugins/WinGet.Manifest/Assets/Schemas/WinGetManifest/latest/manifest.installer.latest.json" -Raw | ConvertFrom-Json -AsHashtable
$schemaId = $rawSchema['$id']
$rawFixture = Get-Content -LiteralPath "$PSScriptRoot/../tests/fixtures/mixed.request.json" -Raw
$cases = @(
  @{ Name = 'valid' }
  @{ Name = 'required'; Edit = { param($document) $document.Remove('PackageIdentifier') } }
  @{ Name = 'role-const'; Edit = { param($document) $document.ManifestType = 'Installer' } }
  @{ Name = 'nested-type'; Edit = { param($document) $document.Installers[0].InstallerUrl = $false } }
  @{ Name = 'unknown'; Edit = { param($document) $document.Installers[0].UnknownField = @(1, 2) } }
  @{ Name = 'casing'; Edit = { param($document) $document.Installers[0].InstallerSwitches = @{ silent = '/qn' } } }
  @{ Name = 'hash-pattern'; Edit = { param($document) $document.Installers[0].InstallerSha256 = 'X' * 64 } }
  @{ Name = 'architecture-enum'; Edit = { param($document) $document.Installers[0].Architecture = 'unknown' } }
  @{ Name = 'duplicate-items'; Edit = { param($document) $document.InstallModes = @('silent', 'silent') } }
  @{ Name = 'exclusive-markets'; Edit = { param($document) $document.Markets = @{ AllowedMarkets = @('US'); ExcludedMarkets = @('CA') } } }
  @{ Name = 'valid-markets'; Edit = { param($document) $document.Markets = @{ AllowedMarkets = @('US') } } }
  @{ Name = 'invalid-date'; Edit = { param($document) $document.ReleaseDate = '2025-02-29' } }
  @{ Name = 'return-code-bounds'; Edit = { param($document) $document.InstallerSuccessCodes = @(4294967296L, -2147483649L) } }
  @{ Name = 'prohibited-zero'; Edit = { param($document) $document.InstallerSuccessCodes = @(0) } }
)
$rows = @(foreach ($case in $cases) {
    $document = (ConvertFrom-Json -InputObject $rawFixture -AsHashtable).documents | Where-Object ManifestType -CEQ installer
    if ($case.Edit) { $null = & $case.Edit $document }
    $result = Get-YamlSchemaValidationResult -InputObject $document -Schema $rawSchema -ValidatePropertyNames
    [ordered]@{
      name = $case.Name; schemaId = $schemaId; document = $document
      diagnostics = @($result.Diagnostics | Select-Object Keyword, Reason, Field)
    }
  })
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$evidence = [ordered]@{
  engineSha256 = (Get-FileHash -LiteralPath $module).Hash
  schemaSha256 = (Get-FileHash -LiteralPath "$plugins/WinGet.Manifest/Assets/Schemas/WinGetManifest/latest/manifest.installer.latest.json").Hash
  cases        = $rows
}
[IO.File]::WriteAllText($output, (ConvertTo-Json -InputObject $evidence -Depth 32), [Text.UTF8Encoding]::new($false))
"Captured $($rows.Count) PowerShell schema cases."
