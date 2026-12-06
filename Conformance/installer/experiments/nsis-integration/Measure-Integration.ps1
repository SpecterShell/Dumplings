#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param (
  [string]$FixtureRoot,
  [ValidateSet('DBeaver', 'Tencent')][string[]]$Fixture = @('DBeaver', 'Tencent'),
  [ValidateRange(1, 5)][int]$Rounds = 1,
  [ValidateRange(0, 10)][int]$WarmSamples = 2
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
if (!$FixtureRoot) { $FixtureRoot = Join-Path (Split-Path $repo -Parent) 'Dumplings-TestFixtures' }
$inputs = @{
  DBeaver = @{
    Path = 'Installers/NSIS/DBeaver.DBeaver.Community/26.1.3/dbeaver-ce-26.1.3-windows-x86_64.exe'
    Hash = 'DF3E522E3DBD4E6A7F91DCD8E422A0BE13220D2E895A681B5B6732ADB518297D'; Scope = 'user'
  }
  Tencent = @{
    Path = 'Installers/NSIS/Tencent.TencentMeeting/3.44.10.457/TencentMeeting_0300000000_3.44.10.457_x86_64.publish.exe'
    Hash = '91C02F0877B83052B4D2C0C20736ED1CA6DBC64F5FB09DA3911A5DE91A51BD93'; Scope = ''
  }
}

foreach ($name in $Fixture) {
  $file = Get-Item -LiteralPath (Join-Path $FixtureRoot $inputs[$name].Path)
  if ($file -isnot [IO.FileInfo] -or (Get-FileHash -LiteralPath $file.FullName).Hash -cne $inputs[$name].Hash) { throw "Wrong fixture: $($file.FullName)" }
  $inputs[$name].Path = $file.FullName
  $inputs[$name].Length = $file.Length
}
$runId = [datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$run = Join-Path $repo "Sandbox/Evidence/nsis-native-experiments/integration/$runId"
$build = [IO.Directory]::CreateDirectory((Join-Path $run 'build')).FullName
Write-Host "Evidence: $run"

Add-Type -Path (Join-Path $PSScriptRoot 'RegistryProjection.cs') -CompilerOptions '/optimize' -OutputAssembly (Join-Path $build 'RegistryProjection.dll')
$rust = Join-Path $build 'RegistryProjectionRust.dll'
& rustc --edition=2024 --crate-type=cdylib -C opt-level=3 -C panic=abort -o $rust (Join-Path $PSScriptRoot 'registry_projection.rs')
if ($LASTEXITCODE) { throw "rustc failed: $LASTEXITCODE" }
Add-Type -Path (Join-Path $build 'RegistryProjection.dll')
[NsisIntegration.RegistryProjection]::LoadRust($rust)
$edge = [NsisIntegration.RegistryProjection]::Pack(
  @('Tool', 'tool', 'TOOL', 'Solo', 'solo', 'other'),
  @('SHCTX/1', 'HKCU/2', 'hkcu/2', 'SHCTX/3', 'SHCTX/3', 'HKLM/4'),
  @($true, $false, $false, $true, $true, $false))
if (([NsisIntegration.RegistryProjection]::Managed($edge) -join ',') -cne '1,3,5' -or
  ([NsisIntegration.RegistryProjection]::Rust($edge) -join ',') -cne '1,3,5') { throw 'Registry projection edge vector disagrees.' }

$builder = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
$stock = (& $builder -Plugin Installer.NSIS.InProcess -Destination (Join-Path $run 'stock')).FullName
$simulation = 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSISSimulation.psm1'
$text = [IO.File]::ReadAllText((Join-Path $stock $simulation))
$first = $text.IndexOf('  $SeenRegistryWrites = ', [StringComparison]::Ordinal)
if ($first -lt 0) { throw 'Stock registry projection start not found.' }
$last = $text.IndexOf('  $NestedInstallerEvidence = ', $first, [StringComparison]::Ordinal)
if ($last -lt 0 -or !$text.Substring($first, $last - $first).Contains('$SeenRegistryWrites.Add($WriteKey)')) { throw 'Stock registry projection changed.' }
$implementation = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'RegistryProjection.ps1') -Raw
$stages = @{ Stock = $stock }
foreach ($mode in 'Managed', 'Rust') {
  $stage = Join-Path $run $mode
  Copy-Item -LiteralPath $stock -Destination $stage -Recurse
  $path = Join-Path $stage $simulation
  $body = $implementation.Replace('__IMPLEMENTATION__', $mode).TrimEnd()
  $patched = $text.Substring(0, $first) + $body + "`r`n" + $text.Substring($last)
  [IO.File]::WriteAllText($path, $patched)
  $errors = $null
  $null = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errors)
  if ($errors) { throw "Invalid experimental module: $errors" }
  $stages[$mode] = $stage
}

$toolchain = @{
  PowerShell = $PSVersionTable.PSVersion.ToString(); DotNet = [Environment]::Version.ToString(); Rust = (rustc -vV) -join "`n"
  OS                = [Runtime.InteropServices.RuntimeInformation]::OSDescription
  Architecture      = [string][Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture
  LogicalProcessors = [Environment]::ProcessorCount
}
$settings = [ordered]@{ Toolchain = $toolchain; Rounds = $Rounds; WarmSamples = $WarmSamples; Fixtures = [ordered]@{}; SimulationSha256 = @{} }
foreach ($name in $Fixture) { $settings.Fixtures[$name] = $inputs[$name] }
foreach ($mode in $stages.Keys) { $settings.SimulationSha256[$mode] = (Get-FileHash -LiteralPath (Join-Path $stages[$mode] $simulation)).Hash }
$settings | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $run 'settings.json')

$rollup = [Collections.Generic.List[object]]::new()
$modes = 'Stock', 'Managed', 'Rust'
$index = 0
foreach ($name in $Fixture) {
  $descriptor = $inputs[$name]
  $readings = [Collections.Generic.List[object]]::new()
  for ($round = 0; $round -lt $Rounds; $round++) {
    foreach ($position in 0..2) {
      $mode = $modes[($position + $round + $index) % $modes.Count]
      $out = [IO.Directory]::CreateDirectory((Join-Path $run "$name/round-$round/$mode")).FullName
      $options = @{ Stage = $stages[$mode]; Installer = $descriptor.Path; OutputPath = $out; Mode = $mode; BuildPath = $build; WarmSamples = $WarmSamples }
      if ($descriptor.Scope) { $options.Scope = $descriptor.Scope }
      Write-Host "$name / round $($round + 1) / $mode"
      $timer = [Diagnostics.Stopwatch]::StartNew()
      & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Measure-Parse.ps1') @options *> (Join-Path $out 'parser.log')
      $processMs = $timer.Elapsed.TotalMilliseconds
      if ($LASTEXITCODE) { throw "Parser process failed: $out/parser.log" }
      $samples = Get-Content -LiteralPath (Join-Path $out 'samples.json') -Raw | ConvertFrom-Json
      $readings.Add([pscustomobject]@{ Mode = $mode; Round = $round + 1; ImportMs = $samples.ImportMs; ProcessMs = $processMs; Samples = $samples.Samples })
    }
  }
  $index++
  $reference = ($readings | Where-Object Mode -EQ 'Stock' | Select-Object -First 1).Samples[0].File
  $expected = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($reference))
  $expectedHash = (Get-FileHash -LiteralPath $reference).Hash
  foreach ($reading in $readings) {
    foreach ($sample in $reading.Samples) {
      $actual = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($sample.File))
      $equal = [Text.Json.Nodes.JsonNode]::DeepEquals($expected, $actual)
      $sample | Add-Member -NotePropertyMembers @{ CompleteJsonParity = $equal; IdenticalBytes = (Get-FileHash -LiteralPath $sample.File).Hash -ceq $expectedHash }
      if (!$equal) { throw "Complete JSON differs: $reference vs $($sample.File)" }
    }
  }
  $rollup.Add([pscustomobject]@{ Fixture = $name; Reference = $reference; Sha256 = $expectedHash; Readings = $readings.ToArray() })
  ConvertTo-Json -InputObject $rollup.ToArray() -Depth 12 | Set-Content -LiteralPath (Join-Path $run 'results.json')
}
Write-Output (Join-Path $run 'results.json')
