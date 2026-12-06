#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param (
  [ValidateSet('DBeaver', 'Tencent', 'BongoCat', 'AList')][string[]]$Case = @('DBeaver', 'Tencent', 'BongoCat', 'AList'),
  [ValidateRange(1, 8)][int]$Rounds = 2,
  [ValidateRange(1, 8)][int]$WarmSamples = 2,
  [switch]$ObservedAdmission,
  [ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9-]*\z')][string]$RunName = (Get-Date -AsUTC -Format 'yyyyMMddTHHmmssfffZ')
)

$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'This experiment uses Windows process peak counters.' }
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$Support = Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support'
. (Join-Path $Support 'TestFixture.ps1')
$Catalog = Import-PowerShellDataFile (Join-Path $Support 'FixtureCatalog.psd1')
$Cases = @{
  DBeaver  = @{
    File = 'dbeaver-ce-26.1.3-windows-x86_64.exe'; Hash = 'DF3E522E3DBD4E6A7F91DCD8E422A0BE13220D2E895A681B5B6732ADB518297D'
    Options = @{ Architecture = 'x64' }
  }
  Tencent  = @{
    File = 'TencentMeeting_0300000000_3.44.10.457_x86_64.publish.exe'; Hash = '91C02F0877B83052B4D2C0C20736ED1CA6DBC64F5FB09DA3911A5DE91A51BD93'
    Options = @{ Architecture = 'x64'; FileSystem = @{}; FileSystemComplete = $true }
  }
  BongoCat = @{
    File = 'BongoCat_1.1.0_x64-setup.exe'; Hash = 'C83F2963CB38056273AA98731704C8DA650A4BB5BEBE4262B4887BA2DB76A935'
    Options = @{ Architecture = 'x64' }
  }
  AList    = @{
    File = 'alist-desktop_3.60.0_x64-setup.exe'; Hash = 'C0C265D634BE94F7855286EA323F907735C144422CF84F87778E63E5F7D70599'
    Options = @{ Architecture = 'x64' }
  }
}
foreach ($Name in $Case) {
  $Spec = $Cases[$Name]
  $Spec.Path = Resolve-DumplingsTestFixturePath -RelativePath $Catalog[$Spec.File]
  if ((Get-DumplingsTestFixtureHash -Path $Spec.Path) -cne $Spec.Hash) { throw "Fixture SHA-256 mismatch: $Name" }
}

$Root = Join-Path $Repo 'Sandbox/Evidence/nsis-native-experiments/registry-cow'
$Run = (New-Item -Path (Join-Path $Root $RunName) -ItemType Directory).FullName
$Stock = Join-Path $Run 'stock'
$Trial = Join-Path $Run 'trial'
$null = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin Installer.NSIS.InProcess -Destination $Stock
Copy-Item -LiteralPath $Stock -Destination $Trial -Recurse
& (Join-Path $PSScriptRoot 'Update-RegistryStage.ps1') -Stage $Trial
$Worker = Join-Path $PSScriptRoot 'Invoke-RegistrySample.ps1'
$Pwsh = Join-Path $PSHOME 'pwsh.exe'
$Provenance = foreach ($Stage in $Stock, $Trial) {
  foreach ($Relative in 'Libraries/Installers/NSISSimulation.psm1', 'Source/Managed/NSIS/NsisBranchCopy.cs', 'Source/Managed/NSIS/RegistryCow.cs') {
    $Path = Join-Path $Stage "Plugins/Installer.NSIS.InProcess/$Relative"
    if (Test-Path -LiteralPath $Path) {
      @{ Path = [IO.Path]::GetRelativePath($Run, $Path); SHA256 = (Get-FileHash -LiteralPath $Path).Hash }
    }
  }
}
@{
  RecordedUtc = [DateTime]::UtcNow.ToString('o'); PSVersion = "$($PSVersionTable.PSVersion)"; DotNet = "$([Environment]::Version)"
  Rounds = $Rounds; WarmSamples = $WarmSamples; ObservedAdmission = $ObservedAdmission.IsPresent
  Noise   = 'Shared workstation; other benchmark and background load not controlled.'
  Sources = @($Provenance)
} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $Run 'environment.json')

foreach ($Mode in 'Eager', 'Cow') {
  $Sibling = & $Pwsh -NoProfile -NonInteractive -File $Worker -Stage $Trial -Mode $Mode -SiblingTest
  if ($LASTEXITCODE) { throw "Sibling checks failed: $Mode" }
  $Sibling | Set-Content -LiteralPath (Join-Path $Run "siblings-$Mode.json")
}
if ($ObservedAdmission) {
  $Sibling = & $Pwsh -NoProfile -NonInteractive -File $Worker -Stage $Trial -Mode Cow -SiblingTest -ObservedEnumFree
  if ($LASTEXITCODE) { throw 'Observed-admission enum guard check failed.' }
  $Sibling | Set-Content -LiteralPath (Join-Path $Run 'siblings-Observed.json')
}

function Invoke-SampleProcess ($Stage, $Mode, $Name, $Round, $InputFile, $OutputFile, $Warm, [bool]$UseObserved) {
  $Start = [Diagnostics.ProcessStartInfo]::new($Pwsh)
  $Start.UseShellExecute = $false
  $Start.CreateNoWindow = $true
  $Start.RedirectStandardInput = $Start.RedirectStandardOutput = $Start.RedirectStandardError = $true
  foreach ($Arg in '-NoProfile', '-NonInteractive', '-File', $Worker, '-Stage', $Stage, '-Mode', $Mode,
    '-InputFile', $InputFile, '-OutputFile', $OutputFile, '-WarmSamples', $Warm) { $Start.ArgumentList.Add([string]$Arg) }
  if ($UseObserved) { $Start.ArgumentList.Add('-ObservedEnumFree') }
  $Clock = [Diagnostics.Stopwatch]::StartNew()
  $Child = [Diagnostics.Process]::Start($Start)
  try {
    $ErrorText = $Child.StandardError.ReadToEndAsync()
    for ($Index = 0; $Index -le $Warm; $Index++) {
      $Line = $Child.StandardOutput.ReadLineAsync().WaitAsync([TimeSpan]::FromMinutes(3)).GetAwaiter().GetResult()
      if (-not $Line) { throw "$Name/$Mode stopped before sample $Index. $($ErrorText.GetAwaiter().GetResult())" }
      $Sample = ConvertFrom-Json -InputObject $Line -AsHashtable
      $Child.Refresh()
      $Sample.Case = $Name
      $Sample.Mode = $Mode
      $Sample.Round = $Round
      $Sample.ObservedEnumFree = $UseObserved
      $Sample.StartToReportMs = $Clock.Elapsed.TotalMilliseconds
      $Sample.PeakWorkingSetBytes = $Child.PeakWorkingSet64
      $Sample.PeakPrivateCommitBytes = $Child.PeakPagedMemorySize64
      $Sample.CumulativeCpuMs = $Child.TotalProcessorTime.TotalMilliseconds
      if ($Sample.Sample -ne $Index -or $Sample.PeakWorkingSetBytes -le 0 -or $Sample.PeakPrivateCommitBytes -le 0) {
        throw "Invalid process snapshot: $Name/$Mode/$Index"
      }
      $Child.StandardInput.WriteLine()
      $Child.StandardInput.Flush()
      [pscustomobject]$Sample
    }
    if (-not $Child.WaitForExit(30000)) { throw "$Name/$Mode did not exit after the final sample." }
    $Errors = $ErrorText.GetAwaiter().GetResult()
    if ($Child.ExitCode -ne 0 -or $Errors) { throw "$Name/$Mode failed: $Errors" }
  } finally {
    if (-not $Child.HasExited) { $Child.Kill($true); $Child.WaitForExit() }
    $Child.Dispose()
  }
}

$Records = [Collections.Generic.List[object]]::new()
$CaseIndex = 0
foreach ($Name in $Case) {
  $Dir = (New-Item -Path (Join-Path $Run $Name) -ItemType Directory).FullName
  $InputFile = Join-Path $Dir 'input.json'
  $Cases[$Name] | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $InputFile
  $Baseline = Join-Path $Dir 'Stock.json'
  $null = Invoke-SampleProcess $Stock Stock $Name 0 $InputFile $Baseline 0
  $BaselineHash = (Get-FileHash -LiteralPath $Baseline).Hash
  $Expected = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($Baseline))
  $UseObserved = $false
  if ($ObservedAdmission) {
    $PreflightFile = Join-Path $Dir 'preflight.json'
    $Preflight = Invoke-SampleProcess $Trial Eager $Name 0 $InputFile $PreflightFile 0
    $Node = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($PreflightFile))
    if (-not [Text.Json.Nodes.JsonNode]::DeepEquals($Expected, $Node)) { throw "Eager preflight differs: $Name" }
    $UseObserved = $Preflight.Counters.EnumerationsAfterFork -eq 0
    $Preflight | Add-Member -NotePropertyMembers @{ AdmitObservedCow = $UseObserved }
    $Preflight | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Dir 'admission.json')
    Write-Host "$Name observed admission: $UseObserved ($($Preflight.Counters.EnumerationsAfterFork) enum calls after forks)"
  }
  for ($Round = 0; $Round -lt $Rounds; $Round++) {
    $Order = if (($Round + $CaseIndex) % 2) { 'Cow', 'Eager' } else { 'Eager', 'Cow' }
    foreach ($Mode in $Order) {
      Write-Host "$Name round $($Round + 1) $Mode"
      $OutputFile = Join-Path $Dir "$($Round + 1)-$Mode.json"
      $Samples = @(Invoke-SampleProcess $Trial $Mode $Name ($Round + 1) $InputFile $OutputFile $WarmSamples ($UseObserved -and $Mode -ceq 'Cow'))
      $Actual = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($OutputFile))
      if (-not [Text.Json.Nodes.JsonNode]::DeepEquals($Expected, $Actual)) { throw "Full inspection differs: $OutputFile" }
      $Hash = (Get-FileHash -LiteralPath $OutputFile).Hash
      foreach ($Sample in $Samples) {
        $Sample | Add-Member -NotePropertyMembers @{
          FullJsonParity = $true; OutputSha256 = $Hash; ByteParity = ($Hash -ceq $BaselineHash)
        }
        $Records.Add($Sample)
      }
    }
  }
  $CaseIndex++
  ConvertTo-Json -InputObject $Records.ToArray() -Depth 10 | Set-Content -LiteralPath (Join-Path $Run 'samples.json')
}
$Run
