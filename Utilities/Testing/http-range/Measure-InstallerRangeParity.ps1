#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Compare static inspection on pinned MSI, MSIX and nested Wise fixtures.
.PARAMETER OutputDirectory
  Fresh directory for reports, raw results and any built stage. No installer is executed.
.PARAMETER BaselineStage
  Existing trusted flat stage. When omitted, use the candidate stage in a separate process.
.PARAMETER CandidateStage
  Existing trusted flat stage. When omitted, stage the current checkout.
.PARAMETER RangeStreamFactory
  Optional trusted script taking the fixture FileInfo and returning a fresh seekable Stream.
  The candidate compares MSIX or MSI metadata against its local oracle.
.PARAMETER Loopback
  Serve pinned fixtures on loopback using the existing test server and measure the production
  WinGet HTTP range stream. This contacts no publishers.
.PARAMETER Replay
  Also run the existing pinned HTTPS byte replay on the selected MSIX fixtures.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$OutputDirectory,
  [ValidateSet('MSIX', 'MSI', 'Wise')][string[]]$Case = @('MSIX', 'MSI', 'Wise'),
  [string]$BaselineStage,
  [string]$CandidateStage,
  [string]$RangeStreamFactory,
  [switch]$Loopback,
  [ValidateRange(0, 10)][int]$WarmSamples = 2,
  [ValidateRange(5, 900)][int]$TimeoutSeconds = 240,
  [switch]$Replay
)

$ErrorActionPreference = 'Stop'
if ($Loopback -and $RangeStreamFactory) { throw 'Choose Loopback or RangeStreamFactory, not both.' }
$Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
. "$Root/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
$Catalog = Import-Csv -LiteralPath "$Root/Utilities/Testing/Data/fixture-catalog.csv"
$Names = [ordered]@{
  MSIX = @('Lamina_11.28000.16.0_x64.msix', 'XmlNotepadPackage_2.9.0.17_AnyCPU.msixbundle')
  MSI  = @('ScreenToGif-2.43.2-x64.msi', 'Tower-13.1.576.msi', 'Figma-125.8.5.msi')
  Wise = @('TI-Connect-4.0.0.218.exe', 'NavigatorPlus-1.42-x86.exe', 'NavigatorPlus-1.42-x64.exe')
}
$Cases = @(foreach ($Family in $Names.Keys) {
    if ($Family -notin $Case) { continue }
    foreach ($Name in $Names[$Family]) {
      $RelativePath = (Resolve-DumplingsTestFixtureCatalogPath -Name $Name).Replace('\', '/')
      $Rows = @($Catalog.Where({ $_.RelativePath -ceq $RelativePath }))
      if ($Rows.Count -ne 1 -or $Rows[0].RecordedSha256 -notmatch '\A[0-9a-f]{64}\z' -or $Rows[0].RecordedLength -notmatch '\A[1-9][0-9]*\z') {
        throw "Expected exactly one pinned fixture: $RelativePath"
      }
      $Path = Resolve-DumplingsTestFixturePath -RelativePath $RelativePath
      if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Pinned fixture is missing: $RelativePath" }
      if ((Get-Item -LiteralPath $Path).Length -ne [long]$Rows[0].RecordedLength -or
        (Get-FileHash -LiteralPath $Path).Hash -ne $Rows[0].RecordedSha256) { throw "Fixture pin mismatch: $RelativePath" }
      [ordered]@{ Family = $Family; Name = $Name; RelativePath = $RelativePath; Path = $Path; Length = [long]$Rows[0].RecordedLength; Sha256 = $Rows[0].RecordedSha256 }
    }
  })
if ($RangeStreamFactory) { $RangeStreamFactory = (Get-Item -LiteralPath $RangeStreamFactory).FullName }
if (Test-Path -LiteralPath $OutputDirectory) { throw "Output directory already exists: $OutputDirectory" }
$Out = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
$Plugins = @(if ('MSIX' -in $Case) { 'Installer.MSIX' }; if ('MSI' -in $Case -or 'Wise' -in $Case) { 'Installer.MSI.InProcess' }; if ('Wise' -in $Case) { 'Installer.Wise' })
if (!$CandidateStage) {
  $StageIds = @($Plugins)
  if ('Installer.MSI.InProcess' -in $Plugins) { $StageIds += 'Installer.MSI' }
  if ($Loopback) { $StageIds += 'WinGet.Download' }
  $CandidateStage = (& "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$Out/stage" -Plugin $StageIds).FullName
}
$CandidateStage = (Resolve-Path -LiteralPath $CandidateStage).ProviderPath
$BaselineStage = if ($BaselineStage) { (Resolve-Path -LiteralPath $BaselineStage).ProviderPath } else { $CandidateStage }
$Scratch = (New-Item -ItemType Directory -Path "$Out/scratch").FullName
$Config = "$Out/run.json"
@{ Cases = $Cases; Plugins = $Plugins; WarmSamples = $WarmSamples; RangeStreamFactory = $RangeStreamFactory; Scratch = $Scratch; Loopback = [bool]$Loopback } |
  ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Config

$Runs = foreach ($Side in 'Baseline', 'Candidate') {
  $Stage = $Side -eq 'Baseline' ? $BaselineStage : $CandidateStage
  $Process = [Diagnostics.Process]::new()
  $Process.StartInfo.FileName = (Get-Process -Id $PID).Path
  $Process.StartInfo.UseShellExecute = $false
  $Process.StartInfo.CreateNoWindow = $true
  foreach ($Arg in '-NoProfile', '-NonInteractive', '-File', "$PSScriptRoot/Read-InstallerRangeSample.ps1", '-Config', $Config, '-Stage', $Stage, '-Side', $Side) {
    $Process.StartInfo.ArgumentList.Add($Arg)
  }
  try {
    $null = $Process.Start()
    if (!$Process.WaitForExit($TimeoutSeconds * 1000)) {
      $Process.Kill($true)
      $Process.WaitForExit()
      throw "$Side exceeded the ${TimeoutSeconds}s process timeout."
    }
    if ($Process.ExitCode) { throw "$Side sample failed (exit $($Process.ExitCode))." }
  } finally { $Process.Dispose() }
  $Json = Get-Content -LiteralPath "$Out/$Side.json" -Raw
  $JsonOptions = [Text.Json.JsonDocumentOptions]::new()
  $JsonOptions.MaxDepth = 128
  @{ Data = $Json | ConvertFrom-Json -AsHashtable; Tree = [Text.Json.Nodes.JsonNode]::Parse($Json, $null, $JsonOptions) }
}

$Results = @(for ($Index = 0; $Index -lt $Cases.Count; $Index++) {
    $Fixture = $Cases[$Index]
    $Before = $Runs[0].Data.Cases[$Index]
    $After = $Runs[1].Data.Cases[$Index]
    $Equal = [Text.Json.Nodes.JsonNode]::DeepEquals($Runs[0].Tree['Cases'][$Index]['Result'], $Runs[1].Tree['Cases'][$Index]['Result'])
    $Http = if ($Replay -and $Fixture.Family -eq 'MSIX') {
      # The replay uses the sidecar URI, but the fixture was already independently pinned by the catalog.
      try { & "$PSScriptRoot/Measure-MSIXRangeRead.ps1" -Path $Fixture.Path -Replay }
      catch { [ordered]@{ Replay = 'Failed'; Error = $_.Exception.Message } }
    }
    [pscustomobject][ordered]@{
      Fixture = $Fixture.RelativePath; Bytes = $Fixture.Length; FixtureSha256 = $Fixture.Sha256
      Inspect = $After.Result.Inspect.Status; InspectParity = $Equal; ByteIdenticalResult = $Before.ResultSha256 -ceq $After.ResultSha256
      NestedMsi = $After.Result.NestedMsi; Partial = $After.Partial
      HttpReplay = $Http
    }
  })
$Report = [ordered]@{
  SchemaVersion = 1; PowerShell = $PSVersionTable.PSVersion.ToString(); DotNet = [Environment]::Version.ToString()
  SameStage = $BaselineStage -eq $CandidateStage; Baseline = $Runs[0].Data.Modules; Candidate = $Runs[1].Data.Modules
  Cases = $Results
}
$Report | ConvertTo-Json -Depth 20 -WarningAction Stop | Set-Content -LiteralPath "$Out/summary.json"
$Results
if ($Results.Where({ !$_.InspectParity -or ($_.Partial -and !$_.Partial.Parity) -or ($_.HttpReplay -and $_.HttpReplay.Replay -cne 'MatchedPinnedRanges') }).Count) {
  throw "A parity or replay check failed. See $Out/summary.json and the raw side reports."
}
