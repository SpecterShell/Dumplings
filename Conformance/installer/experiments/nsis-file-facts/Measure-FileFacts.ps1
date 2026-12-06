#Requires -Version 7.4
# SPDX-License-Identifier: MIT
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$Run,
  [ValidateRange(2, 5)][int]$Rounds = 2,
  [ValidateSet('bongocat', 'dbeaver-open', 'tencent-fresh')][string[]]$Fixture = @('bongocat', 'dbeaver-open', 'tencent-fresh'),
  [string]$FixtureRoot = $env:DUMPLINGS_TEST_FIXTURE_ROOT,
  [string]$BeforeFix,
  [ValidateNotNullOrWhiteSpace()][string]$PerformanceMutex = 'Local\Dumplings-NSIS-Native-Performance'
)

$ErrorActionPreference = 'Stop'
$Repository = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$Evidence = Join-Path $Repository 'Sandbox/Evidence/nsis-native-experiments/file-facts'
$Run = (Resolve-Path -LiteralPath $Run).Path
$Relative = [IO.Path]::GetRelativePath($Evidence, $Run)
if ([IO.Path]::IsPathRooted($Relative) -or $Relative -match '^\.\.(?:[\\/]|$)' -or $Relative -eq '.') { throw 'Expected a file-facts run directory.' }
if (!$FixtureRoot) { $FixtureRoot = Join-Path $Repository '../Dumplings-TestFixtures' }
$Definitions = (Import-PowerShellDataFile (Join-Path $PSScriptRoot '../nsis-prebuild/Fixtures.psd1')).Fixtures
$Worker = (Resolve-Path (Join-Path $PSScriptRoot '../nsis-registry-cow/Invoke-RegistrySample.ps1')).Path
$Csv = Join-Path $Run 'samples.csv'
$Stages = @{ baseline = Join-Path $Run 'baseline'; candidate = Join-Path $Run 'candidate' }
if ($BeforeFix) { $Stages['before-fix'] = (Resolve-Path -LiteralPath $BeforeFix).Path }
$Production = Join-Path $Repository 'Modules/Dumplings.Plugins/Plugins/Installer.NSIS.InProcess'
$Provenance = foreach ($Path in 'Libraries/Installers/NSIS.psm1', 'Libraries/Installers/NSISSimulation.psm1', 'Source/Managed/NSIS/NsisBranchCopy.cs') {
  $Checkout = (Get-FileHash -LiteralPath (Join-Path $Production $Path)).Hash
  $Hashes = @{}
  foreach ($Name in $Stages.Keys) { $Hashes[$Name] = (Get-FileHash -LiteralPath (Join-Path $Stages[$Name] "Plugins/Installer.NSIS.InProcess/$Path")).Hash }
  if ($Checkout -cne $Hashes.baseline) { throw "The baseline does not match current production source: $Path" }
  if (($Path -like '*/NSISSimulation.psm1') -eq ($Hashes.baseline -ceq $Hashes.candidate)) {
    throw "Unexpected file-facts stage fingerprint: $Path"
  }
  [ordered]@{ Path = $Path; Checkout = $Checkout; Stages = $Hashes }
}
Import-Module (Join-Path $Repository 'Core/Libraries/Synchronization.psm1') -Scope Local

function Get-FileFactSample ([string]$Key, [string]$Variant, [int]$Round, [string]$InputPath) {
  $JsonPath = Join-Path $Run "$Key-$Round-$Variant.json"
  $Start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
  $Start.UseShellExecute = $false
  $Start.CreateNoWindow = $true
  $Start.RedirectStandardInput = $Start.RedirectStandardOutput = $Start.RedirectStandardError = $true
  foreach ($Argument in '-NoProfile', '-NonInteractive', '-File', $Worker, '-Stage', $Stages[$Variant], '-Mode', 'Stock', '-InputFile', $InputPath, '-OutputFile', $JsonPath) {
    $Start.ArgumentList.Add($Argument)
  }
  $Process = [Diagnostics.Process]::Start($Start)
  $ErrorOutput = $Process.StandardError.ReadToEndAsync()
  try {
    $Line = $Process.StandardOutput.ReadLineAsync().WaitAsync([TimeSpan]::FromMinutes(5)).GetAwaiter().GetResult()
    if (!$Line -or $Process.HasExited) { throw "No live sample: $($ErrorOutput.GetAwaiter().GetResult())" }
    $Timer = $Line | ConvertFrom-Json
    $Process.Refresh()
    $Row = [pscustomobject][ordered]@{
      Fixture = $Key; Variant = $Variant; Round = $Round
      ImportMs = $Timer.ImportMs; ParseMs = $Timer.ParseMs; CpuMs = $Process.TotalProcessorTime.TotalMilliseconds
      AllocatedBytes = $Timer.AllocatedBytes
      PeakWorkingSetBytes = $Process.PeakWorkingSet64; PeakPrivateCommitBytes = $Process.PeakPagedMemorySize64
      JsonSha256 = $null; JsonMatchesCorrected = $null
    }
    $Process.StandardInput.WriteLine()
    $Process.StandardInput.Close()
    if (!$Process.WaitForExit(30000)) { throw 'Sample timed out after releasing the measurement barrier.' }
    if ($Process.ExitCode -ne 0) { throw "Sample failed: $($ErrorOutput.GetAwaiter().GetResult())" }
    $JsonOptions = [Text.Json.JsonDocumentOptions]::new()
    $JsonOptions.MaxDepth = 128
    $Json = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($JsonPath), $null, $JsonOptions)
    $Row.JsonSha256 = (Get-FileHash -LiteralPath $JsonPath).Hash
    @{ Metrics = $Row; Json = $Json; Path = $JsonPath }
  } finally {
    if (!$Process.HasExited) { $Process.Kill(); $Process.WaitForExit() }
    $Process.Dispose()
  }
}

$Cases = foreach ($Key in ($Fixture.ToLowerInvariant() | Select-Object -Unique)) {
  $Definition = $Definitions | Where-Object Key -CEQ $Key
  $Installer = (Get-Item -LiteralPath (Join-Path $FixtureRoot $Definition.Path)).FullName
  if ((Get-FileHash -LiteralPath $Installer).Hash -cne $Definition.Sha256) { throw "Unexpected fixture hash: $Installer" }
  # The existing heap checkpoints use an entirely unscoped DBeaver parse.
  $Options = if ($Key -ceq 'dbeaver-open') { @{} } else { $Definition.Options }
  [ordered]@{ Key = $Key; Path = $Installer; Sha256 = $Definition.Sha256; Options = $Options }
}

Write-Host "Waiting for performance mutex $PerformanceMutex"
Use-Mutex -Name $PerformanceMutex -TimeoutMilliseconds (30 * 60 * 1000) -ScriptBlock {
  $Manifest = Join-Path $Run 'run.json'
  if ((Test-Path -LiteralPath $Csv) -or (Test-Path -LiteralPath $Manifest)) { throw "Measurements already exist: $Run" }
  [ordered]@{
    StartedUtc = [DateTimeOffset]::UtcNow.ToString('o'); PowerShell = "$($PSVersionTable.PSVersion)"; Runtime = [Environment]::Version.ToString()
    PerformanceMutex = $PerformanceMutex; Rounds = $Rounds; Sources = $Provenance; Stages = $Stages; Cases = $Cases
  } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $Manifest

  foreach ($Case in $Cases) {
    $InputPath = Join-Path $Run "$($Case.Key).json"
    @{ Path = $Case.Path; Options = $Case.Options } | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $InputPath
    $Reference = $null
    for ($Round = 0; $Round -lt $Rounds; $Round++) {
      $Order = if ($Round % 2) { 'candidate', 'baseline' } else { 'baseline', 'candidate' }
      foreach ($Variant in $Order) {
        $Sample = Get-FileFactSample $Case.Key $Variant $Round $InputPath
        if ($null -eq $Reference) { $Reference = $Sample.Json }
        $Row = $Sample.Metrics
        $Row.JsonMatchesCorrected = [Text.Json.Nodes.JsonNode]::DeepEquals($Reference, $Sample.Json)
        $Row | Export-Csv -LiteralPath $Csv -Append -NoTypeInformation
        if (!$Row.JsonMatchesCorrected) { throw "Full inspection JSON mismatch: $($Sample.Path)" }
        $Row
      }
    }
    if ($Stages.ContainsKey('before-fix')) {
      $Sample = Get-FileFactSample $Case.Key 'before-fix' -1 $InputPath
      $Row = $Sample.Metrics
      $Row.JsonMatchesCorrected = [Text.Json.Nodes.JsonNode]::DeepEquals($Reference, $Sample.Json)
      $Row | Export-Csv -LiteralPath $Csv -Append -NoTypeInformation
      $Row
    }
  }
}
