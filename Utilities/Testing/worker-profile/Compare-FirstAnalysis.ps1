#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Compare import, first use and reuse in alternating fresh processes for two trusted plugin stages.
.PARAMETER Before
  Baseline stage containing WinGet.Analysis, optionally instrumented by Measure.ps1.
.PARAMETER After
  Candidate with the same plugin closure.
.PARAMETER Fixture
  Local installer to inspect statically.
.PARAMETER Destination
  New directory for observations. Hashing the result is outside the timed operation.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$Before,
  [Parameter(Mandatory)][string]$After,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$Destination,
  [ValidateRange(1, 15)][int]$Rounds = 3
)

$ErrorActionPreference = 'Stop'
$Fixture = (Resolve-Path -LiteralPath $Fixture).ProviderPath
$Output = (New-Item -ItemType Directory -Path $Destination -ErrorAction Stop).FullName
$samples = [Collections.Generic.List[object]]::new()
foreach ($round in 1..$Rounds) {
  $order = if ($round % 2) { 'Before', 'After' } else { 'After', 'Before' }
  foreach ($side in $order) {
    $stage = (Resolve-Path -LiteralPath $(if ($side -eq 'Before') { $Before } else { $After })).ProviderPath
    $row = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
      param($Stage, $Fixture, $Scratch)
      $ErrorActionPreference = 'Stop'
      $Global:DumplingsCache = $Scratch
      $loader = Join-Path $Stage 'Import-Plugins.original.ps1'
      if (!(Test-Path -LiteralPath $loader)) { $loader = Join-Path $Stage 'Import-Plugins.ps1' }
      $timer = [Diagnostics.Stopwatch]::StartNew()
      $null = & $loader
      $importMs = $timer.Elapsed.TotalMilliseconds
      $calls = foreach ($i in 1..2) {
        $timer.Restart()
        $analysis = Get-InstallerAnalysis -Path $Fixture
        $ms = $timer.Elapsed.TotalMilliseconds
        if (!$analysis.DetectedFamilies) { throw 'Installer was not recognized.' }
        $bytes = [Text.Encoding]::UTF8.GetBytes(($analysis | ConvertTo-Json -Depth 60 -Compress))
        [pscustomobject]@{ Milliseconds = $ms; Sha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) }
      }
      if ($calls[0].Sha256 -cne $calls[1].Sha256) { throw 'Repeated analysis changed the result.' }
      [pscustomobject]@{ ImportMs = $importMs; FirstMs = $calls[0].Milliseconds; SecondMs = $calls[1].Milliseconds; ResultSha256 = $calls[0].Sha256 }
    } -args $stage, $Fixture, $Output
    if ($LASTEXITCODE -or !$row.ResultSha256) { throw "$side first-use profile failed." }
    $samples.Add([ordered]@{ Round = $round; Stage = $side; ImportMs = $row.ImportMs; FirstMs = $row.FirstMs; SecondMs = $row.SecondMs; ResultSha256 = $row.ResultSha256 })
    if ($row.ResultSha256 -cne $samples[0].ResultSha256) { throw "$side installer analysis changed." }
    ConvertTo-Json -InputObject $samples.ToArray() | Set-Content -LiteralPath (Join-Path $Output 'samples.json')
  }
}
