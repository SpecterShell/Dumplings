#Requires -Version 7.4
param (
  [Parameter(Mandatory)][string]$InstallationRoot,
  [Parameter(Mandatory)][string]$DependencyRoot,
  [Parameter(Mandatory)][string]$FixtureRoot,
  [string]$ManifestVersion,
  [switch]$UseSource,
  [switch]$Concurrent,
  [switch]$ImportContract
)

$ErrorActionPreference = 'Stop'
$env:PSModulePath = $DependencyRoot + [IO.Path]::PathSeparator + (Join-Path $PSHOME 'Modules')
Set-Location -LiteralPath $FixtureRoot

if ($Concurrent) {
  # Prime PowerShell's built-in accelerator cache, which can race before either plugin import runs.
  $TypeAccelerators = [psobject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
  $null = $TypeAccelerators::Get
  $ImportPath = Join-Path $InstallationRoot 'Import-Plugins.ps1'
  $ManifestPath = Join-Path $FixtureRoot 'valid'
  $Barrier = [Threading.Barrier]::new(2)
  $Jobs = @()
  try {
    $Jobs = @(1..2 | ForEach-Object {
        Start-ThreadJob -ScriptBlock {
          $Gate = $Using:Barrier
          $Import = $Using:ImportPath
          $Manifest = $Using:ManifestPath
          $ErrorActionPreference = 'Stop'
          $VersionType = 'Dumplings.Versioning.WinGetVersion'
          if (([Management.Automation.PSTypeName]$VersionType).Type) { throw "$VersionType was loaded before the test started." }
          if (-not $Gate.SignalAndWait([TimeSpan]::FromSeconds(30))) { throw 'Both jobs must reach the cold import barrier.' }
          try {
            $ManifestVersion = '1.12.0'
            & $Import -Plugin WinGet.Manifest
            [pscustomobject]@{
              Type           = ([Management.Automation.PSTypeName]$VersionType).Type
              IsValid        = (Get-WinGetManifestValidationResult -Path $Manifest).IsValid
              SchemaContract = $ManifestVersion -ceq '1.12.0' -and
              (Get-WinGetManifestSchemaUrl -ManifestType version) -ceq 'https://aka.ms/winget-manifest.version.1.28.0.schema.json'
            }
          } catch {
            throw "Concurrent manifest probe failed: $($_.Exception)`n$($_.ScriptStackTrace)"
          }
        }
      })
    if (@($Jobs | Wait-Job -Timeout 45).Count -ne 2) { throw 'Concurrent manifest imports did not finish.' }
    $Results = @($Jobs | Receive-Job -ErrorAction Stop)
    $Types = foreach ($Assembly in [AppDomain]::CurrentDomain.GetAssemblies()) {
      $Type = $Assembly.GetType('Dumplings.Versioning.WinGetVersion', $false, $false)
      if ($Type) { $Type }
    }
    [ordered]@{
      ValidResults     = @($Results | Where-Object IsValid).Count
      SharedType       = $Results.Count -eq 2 -and $null -ne $Results[0].Type -and [object]::ReferenceEquals($Results[0].Type, $Results[1].Type)
      VersionTypeCount = @($Types).Count
      SchemaContracts  = @($Results | Where-Object SchemaContract).Count
    } | ConvertTo-Json -Compress
  } finally {
    $Jobs | Remove-Job -Force
    $Barrier.Dispose()
  }
  return
}

$Script:ForbiddenCalls = 0
foreach ($Command in 'Invoke-WebRequest', 'Invoke-RestMethod', 'Install-Module', 'Install-PSResource', 'winget', 'winget.exe') {
  Set-Item -Path "Function:global:$Command" -Value {
    $Script:ForbiddenCalls++
    throw "Unexpected call to $($MyInvocation.MyCommand.Name)."
  }
}

if ($ImportContract) {
  $ManifestSchemaUrl = 'caller-url'
  $ManifestSchemaDirectUrl = 'caller-direct-url'
}

if ($UseSource) {
  $Lock = Import-PowerShellDataFile (Join-Path $InstallationRoot '../../PowerShellModules.psd1')
  $Yaml = $Lock.Modules | Where-Object Name -CEQ 'powershell-yaml'
  Import-Module $Yaml.Name -RequiredVersion $Yaml.Version -Global
  Add-Type -Path (Join-Path $InstallationRoot 'Plugins/Data.Versioning/Source/Managed/Versioning/Versioning.cs')
  Import-Module (Join-Path $InstallationRoot 'Plugins/Data.Conversion/Data.Conversion.psm1') -Global
  Import-Module (Join-Path $InstallationRoot 'Plugins/Data.YamlSchema/Libraries/Data/YamlSchema.psm1') -Global
  foreach ($Module in 'WinGetManifestSchema', 'WinGetManifestModel', 'WinGetManifestNormalization', 'WinGetManifestSerialization', 'WinGetManifestValidation') {
    Import-Module (Join-Path $InstallationRoot "Plugins/WinGet.Manifest/Libraries/WinGet/$Module.psm1") -Global
  }
} else {
  & (Join-Path $InstallationRoot 'Import-Plugins.ps1') -Plugin WinGet.Manifest
}

if ($ImportContract) {
  $SchemaPath = (Get-Module WinGetManifestSchema).Path
  $Checks = foreach ($Pass in 'load', 'repeat', 'reload') {
    switch ($Pass) {
      'repeat' {
        if ($UseSource) { Import-Module $SchemaPath -Global }
        else { $null = . (Join-Path $InstallationRoot 'Import-Plugins.ps1') -Plugin WinGet.Manifest }
      }
      'reload' { Import-Module $SchemaPath -Force -Global }
    }
    $SchemaModule = Get-Module WinGetManifestSchema
    [ordered]@{
      Pass           = $Pass
      CallerVersion  = $ManifestVersion
      CallerUrl      = $ManifestSchemaUrl
      CallerDirect   = $ManifestSchemaDirectUrl
      DefaultSchema  = (Get-WinGetManifestSchema -ManifestType version)['$id']
      ExplicitSchema = (Get-WinGetManifestSchema -ManifestType version -ManifestVersion $ManifestVersion)['$id']
      Exports        = @($SchemaModule.ExportedFunctions.Keys | Sort-Object)
      VariableCount  = $SchemaModule.ExportedVariables.Count
    }
  }
  $Global:DumplingsPreference = @{ WinGetManifestVersion = '1.12.0' }
  [ordered]@{
    Checks                  = @($Checks)
    Configured              = (Get-WinGetManifestSchema -ManifestType version)['$id']
    Explicit                = Get-WinGetAuthoringManifestVersion -ManifestVersion '1.28.0'
    ConfiguredAfterExplicit = Get-WinGetAuthoringManifestVersion
  } | ConvertTo-Json -Depth 5 -Compress
  return
}

$Valid = Get-WinGetManifestValidationResult -Path (Join-Path $FixtureRoot 'valid')
$Invalid = Get-WinGetManifestValidationResult -Path (Join-Path $FixtureRoot 'invalid')
$Duplicate = Get-WinGetManifestValidationResult -Path (Join-Path $FixtureRoot 'duplicate.yaml')
$Model = Read-WinGetManifest -Path (Join-Path $FixtureRoot 'valid')
$ModelResult = Get-WinGetManifestValidationResult -Manifest $Model
$PassThru = Test-WinGetManifest -Path (Join-Path $FixtureRoot 'valid') -ErrorOnWarning -PassThru

if ($Script:ForbiddenCalls -ne 0) { throw 'Validation tried to acquire data or run WinGet.' }

$BuiltInModuleRoot = $PSHOME + [IO.Path]::DirectorySeparatorChar
$Result = [ordered]@{
  LoadedModules       = @(Get-Module -All | Where-Object { -not $_.Path.StartsWith($BuiltInModuleRoot, [StringComparison]::OrdinalIgnoreCase) } | Select-Object Name, Path)
  YamlVersion         = (Get-Module powershell-yaml).Version.ToString()
  HasInstalledMatcher = [bool](Get-Command Get-WinGetInstalledEntry, Get-WinGetInstalledARPEntry -ErrorAction SilentlyContinue)
  PassedStrict        = $PassThru.IsValid
  AuthoredHasArp      = $Valid.Manifest.Installers[0].Contains('AppsAndFeaturesEntries')
  NormalizedHasArp    = $ModelResult.EffectiveInstallers[0].Contains('AppsAndFeaturesEntries')
  EffectiveSilent     = $Valid.EffectiveInstallers[0].InstallerSwitches.Silent
  Cases               = [ordered]@{}
}
foreach ($Case in @{ Valid = $Valid; Invalid = $Invalid; Duplicate = $Duplicate; Model = $ModelResult }.GetEnumerator()) {
  $Result.Cases[$Case.Key] = $Case.Value | Select-Object IsValid, HasErrors, HasWarnings, PackageIdentifier, PackageVersion, ManifestVersion, Files, Diagnostics
}
ConvertTo-Json -InputObject $Result -Depth 12 -Compress
