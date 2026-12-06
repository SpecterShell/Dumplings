#Requires -Version 7.4
<#
.SYNOPSIS
  Capture the staged PowerShell model and optional native validation for static SDK fixtures.
.PARAMETER OutputDirectory
  Fresh directory for the stage, physical YAML inputs, model JSON and validation evidence.
.PARAMETER Native
  Run only winget validate and --version under the shared WinGet CLI lock.
.PARAMETER CompactionCli
  Built SDK CLI. In addition to read parity, capture both emitters and re-read their static YAML output.
.PARAMETER RequestedManifestVersion
  Qualified authored-model schema revision. Both readers receive identical documents at this revision.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$OutputDirectory,
  [switch]$Native,
  [string]$CompactionCli,
  [Alias('ManifestVersion')][ValidateSet('1.12.0', '1.28.0')][string]$RequestedManifestVersion
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").Path
$output = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
$stage = (& "$repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$output/stage" -Plugin WinGet.Manifest).FullName
$pin = (Import-PowerShellDataFile "$repo/PowerShellModules.psd1").Modules | Where-Object Name -CEQ 'powershell-yaml'
Import-Module -Name $pin.Name -RequiredVersion $pin.Version -ErrorAction Stop
$null = & "$stage/Import-Plugins.ps1" -Plugin WinGet.Manifest
if (!$PSBoundParameters.ContainsKey('RequestedManifestVersion')) { $RequestedManifestVersion = Get-WinGetAuthoringManifestVersion }
foreach ($command in 'Read-WinGetManifest', 'Get-WinGetManifestValidationResult', 'Get-WinGetManifestSchema',
  'Get-WinGetManifestCompactedInstallerData', 'ConvertTo-WinGetManifestDocumentSet') {
  if (!(Get-Command $command).Module.Path.StartsWith("$stage$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) {
    throw "$command did not load from the fresh manifest stage."
  }
}
if ($CompactionCli) { $CompactionCli = (Resolve-Path -LiteralPath $CompactionCli).Path }
if ($Native) {
  if (!$IsWindows) { throw 'Native WinGet validation is available only on Windows.' }
  Import-Module "$repo/Core/Libraries/Synchronization.psm1" -ErrorAction Stop
  $winget = (Get-Command winget.exe -CommandType Application -ErrorAction Stop).Source
  $nativeVersion = Use-Mutex -Name 'Local\Dumplings-WinGetCli' -TimeoutMilliseconds 120000 -ScriptBlock {
    $version = & $winget --version
    if ($LASTEXITCODE -ne 0) { throw 'Could not identify native WinGet.' }
    $version
  }
}

function Write-Json($Path, $Value) {
  [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Value -Depth 32), [Text.UTF8Encoding]::new($false))
}

function Write-PhysicalDocumentSet($Documents, $Directory) {
  $identifier = $Documents[0].PackageIdentifier
  $version = $Documents[0].PackageVersion
  $relative = (($identifier.Split('.') + $version) -join '/')
  $leaf = (New-Item -ItemType Directory -Path "$Directory/manifests/$($identifier[0].ToString().ToLowerInvariant())/$relative").FullName
  foreach ($document in $Documents) {
    $type = $document.ManifestType
    $filename = switch -CaseSensitive ($type) {
      { $_ -cin 'version', 'singleton' } { "$identifier.yaml" }
      'installer' { "$identifier.installer.yaml" }
      { $_ -cin 'locale', 'defaultLocale' } { "$identifier.locale.$($document.PackageLocale).yaml" }
      default { throw "Unexpected fixture role: $type" }
    }
    $header = "# yaml-language-server: `$schema=https://aka.ms/winget-manifest.$type.$($document.ManifestVersion).schema.json"
    [IO.File]::WriteAllText((Join-Path $leaf $filename), "$header`n`n$(ConvertTo-Yaml -Data $document)", [Text.UTF8Encoding]::new($false))
  }
  if ($Documents.Count -eq 1) { Join-Path $leaf "$identifier.yaml" } else { $leaf }
}

function ConvertTo-ModelProjection($Model) {
  $projected = [ordered]@{
    packageIdentifier = $Model.PackageIdentifier; packageVersion = $Model.PackageVersion; manifestVersion = $Model.ManifestVersion
    installerDefaults = $Model.InstallerDefaults; installers = @($Model.Installers); defaultLocalization = $Model.DefaultLocalization
    localizations = @($Model.Localizations); sourceFormat = $Model.SourceFormat
  }
  if ($Model.Channel) { $projected.channel = $Model.Channel }
  if ($Model.Moniker) { $projected.moniker = $Model.Moniker }
  $projected
}

function Get-ValidationEvidence($Name, $Path) {
  $staged = Get-WinGetManifestValidationResult -Path $Path
  $nativeResult = if ($Native) {
    Use-Mutex -Name 'Local\Dumplings-WinGetCli' -TimeoutMilliseconds 120000 -ScriptBlock {
      $text = & $winget validate --manifest $Path --disable-interactivity 2>&1
      [ordered]@{ exitCode = $LASTEXITCODE; output = @($text | ForEach-Object ToString) }
    }
  }
  [ordered]@{
    fixture = $Name; stagedValid = $staged.IsValid; stagedErrors = @($staged.Errors | Select-Object Id, Field, Message)
    stagedWarnings = @($staged.Warnings | Select-Object Id, Field, Message); native = $nativeResult
  }
}

$schema = Get-WinGetManifestSchema -ManifestType installer -ManifestVersion $RequestedManifestVersion -Raw
$localeSchema = Get-WinGetManifestSchema -ManifestType defaultLocale -ManifestVersion $RequestedManifestVersion -Raw
Write-Json "$output/catalog.json" ([ordered]@{
    manifestVersion       = $RequestedManifestVersion
    installerFields       = @($schema.definitions.Installer.properties.Keys)
    compactableFields     = @(Get-WinGetInstallerPropertyCatalog -ManifestVersion $RequestedManifestVersion -RootOnly)
    singletonLocaleFields = @($localeSchema.properties.Keys | Where-Object { $_ -cnotin @('PackageIdentifier', 'PackageVersion', 'ManifestVersion', 'ManifestType', 'Moniker') })
  })

$compactionValidation = [Collections.Generic.List[object]]::new()
$validation = @(foreach ($fixture in Get-ChildItem -LiteralPath "$PSScriptRoot/fixtures" -Filter '*.request.json' -File | Sort-Object Name) {
    $name = $fixture.Name -replace '\.request\.json$', ''
    $inputRequest = ConvertFrom-Json -InputObject (Get-Content -LiteralPath $fixture.FullName -Raw) -AsHashtable
    $documents = $inputRequest.documents
    foreach ($document in $documents) { $document.ManifestVersion = $RequestedManifestVersion }
    $request = ConvertTo-Json -InputObject $inputRequest -Depth 32 -Compress
    $path = Write-PhysicalDocumentSet $documents "$output/$name"
    $model = Read-WinGetManifest -Path $path
    Write-Json "$output/$name.model.json" (ConvertTo-ModelProjection $model)
    Get-ValidationEvidence $name $path

    if ($CompactionCli) {
      $compacted = Get-WinGetManifestCompactedInstallerData -Manifest $model
      Write-Json "$output/$name.ps-compact.json" ([ordered]@{ defaults = $compacted.Defaults; installers = @($compacted.Installers) })
      $written = ConvertTo-WinGetManifestDocumentSet -Manifest $model
      $writtenDocs = @($written.Version, $written.Installer, $written.DefaultLocale) + @($written.Locales)
      Write-Json "$output/$name.ps-written.json" $writtenDocs
      $writtenPath = Write-PhysicalDocumentSet $writtenDocs "$output/$name-ps-written"
      Write-Json "$output/$name.ps-reread.model.json" (ConvertTo-ModelProjection (Read-WinGetManifest -Path $writtenPath))

      $response = $request | & dotnet $CompactionCli compact-authored-document-set
      if ($LASTEXITCODE -ne 0) { throw "SDK compaction failed for ${name}: $response" }
      $emitted = (ConvertFrom-Json -InputObject $response -AsHashtable).documents
      Write-Json "$output/$name.sdk-written.json" $emitted
      $sdkPath = Write-PhysicalDocumentSet $emitted "$output/$name-sdk-written"
      Write-Json "$output/$name.sdk-reread.model.json" (ConvertTo-ModelProjection (Read-WinGetManifest -Path $sdkPath))
      $compactionValidation.Add((Get-ValidationEvidence $name $sdkPath))
    }
  })
Write-Json "$output/validation.json" ([ordered]@{ wingetVersion = $nativeVersion; fixtures = $validation; emittedFixtures = $compactionValidation.ToArray() })
$output
