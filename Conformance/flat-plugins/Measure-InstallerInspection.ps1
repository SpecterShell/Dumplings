#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Compare preset-selected and directly imported Inspect operations on pinned, local installers.
.PARAMETER RelativePath
  Installer paths in fixture-catalog.csv. Defaults to the checked-in inspection corpus.
.PARAMETER OutputDirectory
  New directory for stages, raw measurements and full inspection JSON. Use a transient evidence directory.
.PARAMETER WarmSamples
  Additional inspections after the first call in the same host. Each backend starts in a fresh PowerShell process.
.PARAMETER FixtureRoot
  Local fixture cache. No installers are fetched or executed.
#>
[CmdletBinding()]
param (
  [string[]]$RelativePath = (Get-Content -LiteralPath (Join-Path $PSScriptRoot '../installer/inspection-corpus.txt')),
  [Parameter(Mandatory)][string]$OutputDirectory,
  [ValidateRange(1, 20)][int]$WarmSamples = 3,
  [string]$FixtureRoot = $env:DUMPLINGS_TEST_FIXTURE_ROOT
)
$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if (!$FixtureRoot) { $FixtureRoot = Join-Path $Root '../Dumplings-TestFixtures' }
$Catalog = Import-Csv (Join-Path $Root 'Utilities/Testing/Data/fixture-catalog.csv')
$Cases = foreach ($Relative in $RelativePath) {
  $Row = @($Catalog.Where({ $_.RelativePath -ceq $Relative }))
  if ($Row.Count -ne 1 -or $Row[0].RecordedSha256 -notmatch '^[0-9a-f]{64}$' -or $Relative -cnotmatch '^Installers/(NSIS|Inno|AdvancedInstaller)/') { throw "Expected one pinned, supported fixture: $Relative" }
  $Family = $Matches[1]
  $File = Get-Item -LiteralPath (Join-Path $FixtureRoot $Relative)
  if ((Get-FileHash -LiteralPath $File.FullName).Hash -ne $Row[0].RecordedSha256) { throw "SHA-256 mismatch: $Relative" }
  [pscustomobject]@{ Family = $Family; Path = $File.FullName; RelativePath = $Relative; Sha256 = $Row[0].RecordedSha256; Bytes = $File.Length }
}
$Out = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
$Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
$Measure = {
  param($Stage, $Fixture, $Family, $Backend, $ResultDir, $Count)
  $ErrorActionPreference = 'Stop'
  $StageClock = [Diagnostics.Stopwatch]::StartNew()
  $null = & (Join-Path $Stage 'Import-Plugins.ps1') -Runtime:($Backend -eq 'preset')
  $Id = "Installer.$Family.InProcess"
  $Manifest = Join-Path $Stage "Plugins/$Id/$Id.psd1"
  if ($Backend -eq 'direct') {
    $Import = @{ Path = $Manifest }
    if ($Family -eq 'AdvancedInstaller') { $Import.Service = Get-AdvancedInstallerMsiService }
    $Registry = New-InstallerFamilyRegistry -Plugin (Import-InstallerFamilyPlugin @Import)
  } else {
    $Definitions = @(New-InstallerFamilyPluginDefinition -Path $Manifest
      if ($Family -eq 'AdvancedInstaller') {
        $Service = & (Join-Path $Stage 'Plugins/Installer.AdvancedInstaller/Runtime.ps1')
        $Service.Id = 'Installer.AdvancedInstaller'
        $Service
      })
    Enable-InstallerParserPreset -Path (Join-Path $ResultDir 'preset.yaml') -Catalog $Definitions
    $Registry = Get-EnabledInstallerFamilyRegistry
  }
  $StageClock.Stop()
  $Process = [Diagnostics.Process]::GetCurrentProcess()
  $Records = for ($i = 0; $i -le $Count; $i++) {
    $Cpu = $Process.TotalProcessorTime
    $Allocated = [GC]::GetTotalAllocatedBytes($true)
    $Clock = [Diagnostics.Stopwatch]::StartNew()
    $Reply = Invoke-InstallerFamilyOperation -Registry $Registry -Family $Family -Path $Fixture -Operation Inspect
    $Clock.Stop()
    $DeltaBytes = [GC]::GetTotalAllocatedBytes($true) - $Allocated
    $Process.Refresh()
    $CpuMs = ($Process.TotalProcessorTime - $Cpu).TotalMilliseconds
    $Peak = $Process.PeakWorkingSet64
    $Json = ConvertTo-Json -InputObject $Reply -Depth 100 -Compress -WarningAction Stop
    if (!$i) {
      $First = $Json
      [IO.File]::WriteAllText((Join-Path $ResultDir "$Backend.json"), $Json)
    } elseif (![string]::Equals($First, $Json, [StringComparison]::Ordinal) -and ![Text.Json.Nodes.JsonNode]::DeepEquals([Text.Json.Nodes.JsonNode]::Parse($First), [Text.Json.Nodes.JsonNode]::Parse($Json))) {
      throw "Inspection changed on repeat: $Fixture ($Backend)"
    }
    [ordered]@{
      Phase = $i ? 'Warm' : 'First'; Sample = $i; Ms = $Clock.Elapsed.TotalMilliseconds
      CpuMs                 = $CpuMs
      AllocatedBytes        = $DeltaBytes
      ProcessHighWaterBytes = $Peak
    }
  }
  [ordered]@{ Backend = $Backend; ImportMs = $StageClock.Elapsed.TotalMilliseconds; Samples = $Records } | ConvertTo-Json -Depth 4 -Compress
}
$Stages = @{}
$Index = 0
$Failures = 0
foreach ($Case in $Cases) {
  $Family = $Case.Family
  if (!$Stages.ContainsKey($Family)) {
    $HostPlugin = $Family -eq 'AdvancedInstaller' ? 'Installer.AdvancedInstaller' : 'Installer.Toolkit'
    $Stages[$Family] = (& $Build -Destination "$Out/$Family" -Plugin $HostPlugin, "Installer.$Family.InProcess" -IncludeCore).FullName
  }
  $ResultDir = (New-Item -ItemType Directory -Path (Join-Path $Out (++$Index))).FullName
  $Id = $Family -eq 'AdvancedInstaller' ? 'advanced-installer' : $Family.ToLowerInvariant()
  $PresetLines = @('Version: 1', 'Instances:')
  if ($Family -eq 'AdvancedInstaller') {
    $PresetLines += '  msi-service: { Plugin: Installer.AdvancedInstaller }', '  selected: { Plugin: advanced-installer, Bind: { advanced-installer-msi: msi-service } }'
  } else { $PresetLines += "  selected: { Plugin: $Id }" }
  $PresetLines | Set-Content -LiteralPath "$ResultDir/preset.yaml"
  $Runs = foreach ($Backend in $(if ($Index % 2) { 'preset', 'direct' } else { 'direct', 'preset' })) {
    $Json = & (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -Command $Measure -args $Stages[$Family], $Case.Path, $Family, $Backend, $ResultDir, $WarmSamples
    if ($LASTEXITCODE) { throw "$Backend failed for $($Case.RelativePath)" }
    $Json | ConvertFrom-Json -AsHashtable
  }
  $Direct = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText("$ResultDir/direct.json"))
  $Preset = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText("$ResultDir/preset.json"))
  $Record = [ordered]@{
    Fixture = $Case; PowerShell = $PSVersionTable.PSVersion.ToString(); DotNet = [Environment]::Version.ToString()
    Equivalent = [Text.Json.Nodes.JsonNode]::DeepEquals($Direct, $Preset)
    Applicability = [string]$Direct['Applicability']; DiagnosticKind = [string]$Direct['DiagnosticKind']; Runs = @($Runs)
  }
  $Record | ConvertTo-Json -Depth 8 -Compress | Add-Content -LiteralPath "$Out/results.jsonl"
  if (!$Record.Equivalent -or $Record.Applicability -ne 'match' -or $Record.DiagnosticKind) { $Failures++ }
  [pscustomobject]@{ Fixture = $Case.RelativePath; Equivalent = $Record.Equivalent; Applicability = $Record.Applicability; DiagnosticKind = $Record.DiagnosticKind }
}
if ($Failures) { throw "$Failures inspection pair(s) did not produce matching, complete results. See $Out/results.jsonl." }
