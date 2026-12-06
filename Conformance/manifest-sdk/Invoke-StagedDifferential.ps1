#Requires -Version 7.4
<#
.SYNOPSIS
  Replay physical multi-file fixtures through the staged validator and the compiled SDK CLI.
.PARAMETER CliPath
  The built Dumplings.ManifestSdk.Cli.dll. Run this replay in a fresh pwsh process.
#>
param (
  [Parameter(Mandatory)][string]$CliPath
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$OutputEncoding = [Text.UTF8Encoding]::new($false)
$Cli = (Resolve-Path -LiteralPath $CliPath).Path
$Dotnet = (Get-Command dotnet -CommandType Application | Select-Object -First 1).Source
$Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").Path

function Get-StagedClassification($Diagnostic) {
  switch -CaseSensitive ($Diagnostic.Id) {
    'InconsistentMultiFileManifestFieldValue' { "inconsistent_identity:$($Diagnostic.Field)" }
    'InconsistentMultiFileManifestDefaultLocale' { 'inconsistent_default_locale' }
    'IncompleteMultiFileManifest' { "missing_manifest_type:$($Diagnostic.Value)" }
    'DuplicateMultiFileManifestType' { "duplicate_manifest_type:$($Diagnostic.Value)" }
    'DuplicateMultiFileManifestLocale' { 'duplicate_locale' }
    'RequiredFieldMissing' { "missing_field:$($Diagnostic.Field)" }
    'UnsupportedMultiFileManifestType' {
      if ($Diagnostic.Value -ceq 'singleton') { 'singleton_in_document_set' } else { 'unsupported_manifest_type' }
    }
  }
}

function Get-SdkClassification($Diagnostic, $Documents) {
  switch -CaseSensitive ($Diagnostic.code) {
    { $_ -cin 'missing_field', 'inconsistent_identity' } { "$($Diagnostic.code):$($Diagnostic.path.Split('/')[-1])" }
    'missing_manifest_type' { "$($Diagnostic.code):$($Diagnostic.documentType)" }
    'duplicate_manifest_type' { "$($Diagnostic.code):$($Documents[[int]$Diagnostic.path.Split('/')[2]].ManifestType)" }
    default { $Diagnostic.code }
  }
}

$Cases = @(
  @{ Name = 'consistent'; Expected = @() }
  @{
    Name = 'identity-mismatches'; Expected = @(
      'inconsistent_identity:PackageIdentifier'
      'inconsistent_identity:PackageVersion'
      'inconsistent_identity:ManifestVersion'
    )
    Change = {
      param($Documents)
      $Documents['locale'].PackageIdentifier = 'example.Conformance'
      $Documents['locale'].PackageVersion = '1.0.0'
      $Documents['locale'].ManifestVersion = '1.10.0'
    }
  }
  @{
    Name = 'missing-installer'; Expected = @('missing_manifest_type:installer')
    Change = { param($Documents) $Documents.Remove('installer') }
  }
  @{
    Name = 'duplicate-installer'; Expected = @('duplicate_manifest_type:installer')
    Change = { param($Documents) $Documents['extra'] = $Documents['installer'] }
  }
  @{
    Name = 'duplicate-locale'; Expected = @('duplicate_locale')
    Change = { param($Documents) $Documents['locale'].PackageLocale = 'en-US' }
  }
  @{
    Name = 'default-locale-mismatch'; Expected = @('inconsistent_default_locale')
    Change = { param($Documents) $Documents['version'].DefaultLocale = 'en-us' }
  }
  @{
    Name = 'missing-package-version'; Expected = @('missing_field:PackageVersion')
    Change = { param($Documents) $null = $Documents['locale'].Remove('PackageVersion') }
  }
  @{
    Name = 'unknown-role'; Expected = @('unsupported_manifest_type')
    Change = { param($Documents) $Documents['locale'].ManifestType = 'bogus' }
  }
  @{
    Name = 'mixed-singleton'; Expected = @('singleton_in_document_set')
    Change = { param($Documents) $Documents['locale'].ManifestType = 'singleton' }
  }
  @{
    Name = 'schema-only-failure'; Expected = @()
    Change = { param($Documents) $Documents['installer'].Installers = 'not an array' }
  }
)

$Work = [IO.Directory]::CreateTempSubdirectory('dumplings-manifest-diff-')
$OriginalModulePath = $env:PSModulePath
try {
  $Stage = Join-Path $Work.FullName 'stage'
  $null = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination $Stage -Plugin WinGet.Manifest
  $Pin = (Import-PowerShellDataFile "$Repo/PowerShellModules.psd1").Modules | Where-Object Name -CEQ 'powershell-yaml'
  $Yaml = Get-Module -ListAvailable $Pin.Name | Where-Object Version -EQ ([version]$Pin.Version) | Select-Object -First 1
  if (-not $Yaml) { throw "Provision $($Pin.Name) $($Pin.Version) locally before running this offline replay." }
  # Use the provisioned module directly so Windows does not lock DLLs inside the temporary stage.
  $YamlDirectory = Get-Item -LiteralPath $Yaml.ModuleBase
  if ($YamlDirectory.Name -ne $Pin.Name) { $YamlDirectory = $YamlDirectory.Parent }
  $env:PSModulePath = $YamlDirectory.Parent.FullName + [IO.Path]::PathSeparator + (Join-Path $PSHOME 'Modules')
  $null = & "$Stage/Import-Plugins.ps1" -Plugin WinGet.Manifest
  $LoadedYaml = Get-Module $Pin.Name
  if ($LoadedYaml.ModuleBase -cne $Yaml.ModuleBase -or $LoadedYaml.Version -ne $Yaml.Version) {
    throw 'The stage did not load the selected YAML module.'
  }

  $ManifestLibraries = Join-Path $Stage 'Plugins/WinGet.Manifest/Libraries/WinGet'
  foreach ($Command in @{
      'Get-WinGetManifestValidationResult' = 'WinGetManifestValidation.psm1'
      'Get-WinGetManifestDocumentSet'      = 'WinGetManifestSerialization.psm1'
    }.GetEnumerator()) {
    $ExpectedSource = (Resolve-Path -LiteralPath (Join-Path $ManifestLibraries $Command.Value)).Path
    if ((Get-Command $Command.Key).Module.Path -cne $ExpectedSource) {
      throw "$($Command.Key) was not loaded from the fresh stage."
    }
  }

  $Fixture = Get-Content -LiteralPath "$PSScriptRoot/fixtures/valid.v1.json" -Raw
  $FileNames = @{
    version       = 'Example.Conformance.yaml'
    installer     = 'Example.Conformance.installer.yaml'
    defaultLocale = 'Example.Conformance.locale.en-US.yaml'
    locale        = 'Example.Conformance.locale.fr-FR.yaml'
    extra         = 'Example.Conformance.extra.installer.yaml'
  }
  foreach ($Case in $Cases) {
    $ByRole = @{}
    foreach ($Document in (ConvertFrom-Json -InputObject $Fixture -AsHashtable).documents) {
      $ByRole[$Document.ManifestType] = $Document
    }
    if ($Case.Change) { & $Case.Change $ByRole }
    $Leaf = Join-Path $Work.FullName "$($Case.Name)/manifests/e/Example/Conformance/1.0"
    $null = New-Item -ItemType Directory -Path $Leaf
    foreach ($Entry in $ByRole.GetEnumerator()) {
      $Header = '# yaml-language-server: $schema=https://aka.ms/winget-manifest.{0}.{1}.schema.json' -f $Entry.Value.ManifestType, $Entry.Value.ManifestVersion
      $YamlText = ConvertTo-Yaml -Data $Entry.Value
      Set-Content -LiteralPath (Join-Path $Leaf $FileNames[$Entry.Key]) -Value "$Header`n$YamlText" -Encoding utf8NoBOM
    }

    $Staged = Get-WinGetManifestValidationResult -Path $Leaf
    $Documents = @((Get-WinGetManifestDocumentSet -Path $Leaf).Documents.TypedData)
    $Request = ConvertTo-Json -InputObject @{ contractVersion = 1; documents = $Documents } -Depth 32 -Compress
    $Response = $Request | & $Dotnet $Cli validate-document-set
    $ExitCode = $LASTEXITCODE
    $Sdk = ConvertFrom-Json -InputObject ($Response -join "`n") -AsHashtable

    $Expected = ($Case.Expected | Sort-Object -CaseSensitive) -join ', '
    $StagedClass = ($Staged.Errors | ForEach-Object { Get-StagedClassification $_ } | Sort-Object -CaseSensitive) -join ', '
    $SdkClass = ($Sdk.diagnostics | ForEach-Object { Get-SdkClassification $_ $Documents } | Sort-Object -CaseSensitive) -join ', '
    $ExpectedExit = $Case.Expected.Count -gt 0 ? 1 : 0
    $ExpectedStatus = $ExpectedExit -eq 1 ? 'invalid_document_set' : 'valid'
    if ($StagedClass -cne $Expected -or $SdkClass -cne $Expected -or $ExitCode -ne $ExpectedExit -or
      $Sdk.contractVersion -cne 1 -or $Sdk.status -cne $ExpectedStatus) {
      throw "$($Case.Name): expected [$Expected], staged [$StagedClass], SDK [$SdkClass] ($ExitCode/$($Sdk.status)). Full staged errors: $($Staged.Errors.Id -join ', ')."
    }
    if ($Case.Name -ceq 'consistent' -and -not $Staged.IsValid) {
      throw "The consistent baseline must also pass full staged validation: $($Staged.Errors.Message -join '; ')."
    }
    if ($Case.Name -ceq 'schema-only-failure' -and ($Staged.IsValid -or $Staged.Errors.Id -cnotcontains 'SchemaError')) {
      throw 'The schema-only case must fail staged schema validation without a consistency diagnostic.'
    }
    "$($Case.Name): $(if ($Expected) { $Expected } else { 'consistent' })"
  }
} finally {
  $env:PSModulePath = $OriginalModulePath
  $ResolvedWork = (Resolve-Path -LiteralPath $Work.FullName).Path
  if ($ResolvedWork -ceq $Work.FullName) {
    Remove-Item -LiteralPath $ResolvedWork -Recurse -Force
  }
}
"Passed $($Cases.Count) staged manifest differential cases."
