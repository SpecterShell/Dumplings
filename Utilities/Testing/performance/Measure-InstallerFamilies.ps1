#Requires -Version 7.4
<#
.SYNOPSIS
  Profile one hash-pinned local installer per discovered family in an isolated PowerShell worker.
.DESCRIPTION
  Uses staged in-process inspection, without Expand, VM or installer execution.
  Reports import and cold/warm inspection separately, then collects a post-GC snapshot.
  CaptureResult records a separate inspection outside the measured passes.
  Retries checkout-route failures per family, keeping every attempt and its independent timeout.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$OutputDirectory,
  [string]$FixtureRoot,
  [string]$FixtureCatalog = (Join-Path $PSScriptRoot 'InstallerFixturePins.psd1'),
  [string[]]$Family,
  [string]$StagePath,
  [switch]$CaptureResult,
  [ValidateRange(1, 2)][int]$ThrottleLimit = 1,
  [ValidateRange(15, 900)][int]$TimeoutSeconds = 120,
  [ValidateRange(1, 8)][int]$WarmPasses = 2,
  [ValidateRange(0, 3)][int]$Retries = 1,
  [ValidateRange(0, 120)][int]$RetryDelaySeconds = 10
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'InstallerProfile.Common.ps1')
$Repository = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).ProviderPath
if (!$FixtureRoot) {
  $FixtureRoot = if ($env:DUMPLINGS_TEST_FIXTURE_ROOT) { $env:DUMPLINGS_TEST_FIXTURE_ROOT } else { Join-Path $Repository '../Dumplings-TestFixtures' }
}
$FixtureRoot = (Resolve-Path -LiteralPath $FixtureRoot).ProviderPath
$Requested = @($Family -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Sort-Object -Unique)
if ($StagePath) {
  if ($Requested.Count -ne 1) { throw 'A frozen stage requires exactly one explicit family.' }
  $StagePath = (Resolve-Path -LiteralPath $StagePath).ProviderPath
  if (!(Test-Path -LiteralPath (Join-Path $StagePath 'Plugins') -PathType Container)) { throw 'The frozen stage has no Plugins directory.' }
}
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if ($StagePath -and ($Output -ieq $StagePath -or $Output.StartsWith($StagePath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase))) {
  throw 'Choose an output directory outside the frozen stage.'
}
if (Test-Path -LiteralPath $Output) { throw "Choose a new output directory: $Output" }
$null = New-Item -ItemType Directory -Path $Output
$Pins = Import-PowerShellDataFile -LiteralPath $FixtureCatalog
$Discovery = @(Get-InstallerProfileRoutes $Repository)
$Registry = Join-Path $Repository 'Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
$FileSystem = Join-Path (Split-Path -Parent $Registry) 'FileSystem.psm1'
$Memory = Join-Path $PSScriptRoot '../parser-memory/MemorySampler.cs'
Copy-Item -LiteralPath $Registry, $FileSystem, $Memory -Destination $Output
$Harness = [IO.Directory]::CreateDirectory((Join-Path $Output 'harness')).FullName
$Worker = Join-Path $Harness 'Invoke-InstallerProfileCase.ps1'
Copy-Item -LiteralPath $PSCommandPath, (Join-Path $PSScriptRoot 'Invoke-InstallerProfileCase.ps1'), (Join-Path $PSScriptRoot 'InstallerProfile.Common.ps1'), $FixtureCatalog -Destination $Harness

$Pending = [Collections.Generic.Queue[object]]::new()
$Results = [Collections.Generic.List[object]]::new()
$Selected = if ($Requested.Count) { $Requested } else { @($Discovery.Family | Sort-Object -Unique) }
foreach ($Name in ($Selected | Sort-Object -Unique)) {
  if ($Name -cnotmatch '\A[A-Za-z][A-Za-z0-9-]*\z') { throw "Invalid family key: $Name" }
  $Routes = @($Discovery | Where-Object Family -EQ $Name)
  if (!$Routes.Count -and !$Pins.ContainsKey($Name)) {
    $Results.Add([ordered]@{ Family = $Name; Status = 'FamilyNotDiscovered'; Detail = 'No manifest or host recipe is registered with this profiling key.' })
    continue
  }
  if (!$Pins.ContainsKey($Name)) {
    $Results.Add([ordered]@{ Family = $Name; Status = 'FixtureNotPinned'; Detail = 'No hash-pinned fixture is configured.'; Routes = $Routes })
    continue
  }
  $Pin = $Pins[$Name]
  if (!$Pin.RelativePath -or $Pin.Sha256 -cnotmatch '\A[0-9A-F]{64}\z') { throw "Invalid fixture pin for $Name." }
  $CaseDirectory = [IO.Directory]::CreateDirectory((Join-Path $Output $Name)).FullName
  $CasePath = Join-Path $CaseDirectory 'case.json'
  Write-InstallerProfileJson ([ordered]@{
      Family = $Name; Pin = $Pin; FixtureRoot = $FixtureRoot; Repository = $Repository; WarmPasses = $WarmPasses
      StagePath = $StagePath; CaptureResult = [bool]$CaptureResult
      RegistryModule = Join-Path $Output 'InstallerFamilyRegistry.psm1'
      MemorySampler  = Join-Path $Output 'MemorySampler.cs'
    }) $CasePath
  $Pending.Enqueue([pscustomobject]@{ Family = $Name; Directory = $CaseDirectory; CasePath = $CasePath; Attempt = 1; NotBefore = [datetime]::MinValue })
}

Write-InstallerProfileJson ([ordered]@{
    StartedUtc = [DateTime]::UtcNow; Repository = $Repository; PowerShell = $PSVersionTable.PSVersion.ToString()
    FixtureRoot = $FixtureRoot; TimeoutSeconds = $TimeoutSeconds; WarmPasses = $WarmPasses; ThrottleLimit = $ThrottleLimit
    Retries = $Retries; RetryDelaySeconds = $RetryDelaySeconds; CaptureResult = [bool]$CaptureResult; StagePath = $StagePath; Families = @($Selected); Routes = $Discovery
    UnregisteredPins = @($Pins.Keys | Where-Object { $_ -notin $Discovery.Family } | Sort-Object)
  }) (Join-Path $Output 'run.json')

$Active = [Collections.Generic.List[object]]::new()
try {
  while ($Pending.Count -or $Active.Count) {
    $Ready = $Pending.Count
    for ($N = 0; $N -lt $Ready -and $Active.Count -lt $ThrottleLimit; $N++) {
      $Item = $Pending.Dequeue()
      if ($Item.NotBefore -gt [datetime]::UtcNow) { $Pending.Enqueue($Item); continue }
      $AttemptDirectory = [IO.Directory]::CreateDirectory((Join-Path $Item.Directory "attempt-$($Item.Attempt)")).FullName
      $Start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
      $Start.UseShellExecute = $false
      $Start.CreateNoWindow = $true
      $Start.RedirectStandardOutput = $Start.RedirectStandardError = $true
      foreach ($Argument in @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', $Worker,
          '-CasePath', $Item.CasePath, '-AttemptDirectory', $AttemptDirectory)) { $Start.ArgumentList.Add($Argument) }
      $Process = [Diagnostics.Process]::Start($Start)
      $Active.Add([pscustomobject]@{
          Item = $Item; Directory = $AttemptDirectory; Process = $Process
          Stdout = $Process.StandardOutput.ReadToEndAsync(); Stderr = $Process.StandardError.ReadToEndAsync()
          Timer = [Diagnostics.Stopwatch]::StartNew()
        })
    }
    for ($N = $Active.Count - 1; $N -ge 0; $N--) {
      $Job = $Active[$N]
      $TimedOut = !$Job.Process.HasExited -and $Job.Timer.Elapsed.TotalSeconds -ge $TimeoutSeconds
      if (!$TimedOut -and !$Job.Process.HasExited) { continue }
      if ($TimedOut) { try { $Job.Process.Kill($true) } catch [InvalidOperationException] { if (!$Job.Process.HasExited) { throw } } }
      if (!$Job.Process.WaitForExit(5000)) { throw "Worker for $($Job.Item.Family) did not exit after termination." }
      foreach ($Stream in 'Stdout', 'Stderr') {
        # The process tree is gone. A broken pipe must not create a second unbounded wait.
        $Text = if ($Job.$Stream.Wait(3000)) { $Job.$Stream.GetAwaiter().GetResult() } else { 'Stream did not close after worker exit.' }
        [IO.File]::WriteAllText((Join-Path $Job.Directory "$Stream.log"), $Text)
      }
      $File = Join-Path $Job.Directory 'result.json'
      $PhaseFile = Join-Path $Job.Directory 'phase.txt'
      $Result = if (!$TimedOut -and (Test-Path -LiteralPath $File)) { Get-Content -LiteralPath $File -Raw | ConvertFrom-Json -AsHashtable } else {
        [ordered]@{
          Family = $Job.Item.Family; Status = if ($TimedOut) { 'TimedOut' } else { 'WorkerFailed' }
          Phase  = if (Test-Path -LiteralPath $PhaseFile) { Get-Content -LiteralPath $PhaseFile -Raw } else { 'Startup' }
          Detail = if ($TimedOut) { "Exceeded $TimeoutSeconds seconds including staging and measurement." } else { 'Worker exited without a result; see its logs.' }
        }
      }
      $Result.Attempt = $Job.Item.Attempt
      $Result.AttemptDirectory = $Job.Directory
      $Result.WorkerExitCode = $Job.Process.ExitCode
      $Result.WorkerMilliseconds = $Job.Timer.Elapsed.TotalMilliseconds
      Write-InstallerProfileJson $Result (Join-Path $Job.Directory 'attempt.json')
      $Job.Process.Dispose()
      $Active.RemoveAt($N)
      $Retriable = $Result.Status -in 'RouteUnavailable', 'WorkerFailed' -or ($Result.Status -eq 'Failed' -and $Result.Phase -in 'Discovery', 'Stage', 'Import')
      if ($Retriable -and $Job.Item.Attempt -le $Retries) {
        $Job.Item.Attempt++
        $Job.Item.NotBefore = [datetime]::UtcNow.AddSeconds($RetryDelaySeconds)
        $Pending.Enqueue($Job.Item)
      } else { $Results.Add($Result) }
      Write-Host "$($Result.Family) #$($Result.Attempt): $($Result.Status) [$($Result.Phase)]"
    }
    if ($Pending.Count -or $Active.Count) { Start-Sleep -Milliseconds 250 }
  }
} finally {
  foreach ($Job in $Active) {
    try { if (!$Job.Process.HasExited) { $Job.Process.Kill($true) } }
    finally { $Job.Process.Dispose() }
  }
  Write-InstallerProfileJson @($Results | Sort-Object Family) (Join-Path $Output 'results.json')
  $Summary = foreach ($Result in ($Results | Sort-Object Family)) {
    $Cold = $null
    if ($Result.Samples.Count) { $Cold = $Result.Samples[0] }
    $Warm = @($Result.Samples | Where-Object { $_ -and !$_.Warmup })
    $Times = @($Warm.Milliseconds | Sort-Object)
    $Bytes = @($Warm.AllocatedBytes | Sort-Object)
    $MidLow = [math]::Floor(($Warm.Count - 1) / 2)
    $MidHigh = [math]::Ceiling(($Warm.Count - 1) / 2)
    [pscustomobject]@{
      Family = $Result.Family; Status = $Result.Status; Phase = $Result.Phase; RegisteredId = $Result.RegisteredId
      Route = $Result.Route.Plugin; MeasurementRoute = $Result.MeasurementRoute
      Fixture = $Result.Fixture.Path; FixtureBytes = $Result.Fixture.Bytes; FixtureSha256 = $Result.Fixture.Sha256
      ImportMs = $Result.ImportMilliseconds; ImportAllocatedBytes = $Result.ImportAllocatedBytes
      ColdMs = $Cold.Milliseconds; ColdAllocatedBytes = $Cold.AllocatedBytes
      WarmSamples              = $Warm.Count
      MedianWarmMs             = if ($Warm.Count) { ($Times[$MidLow] + $Times[$MidHigh]) / 2 }
      MedianWarmAllocatedBytes = if ($Warm.Count) { ($Bytes[$MidLow] + $Bytes[$MidHigh]) / 2 }
      PostGcManagedBytes = $Result.PostGc.ManagedBytes; PostGcPrivateBytes = $Result.PostGc.PrivateBytes
      PostGcWorkingSetBytes = $Result.PostGc.WorkingSetBytes; LifetimePeakWorkingSetBytes = $Result.AfterRelease.LifetimePeakWorkingSetBytes
      LastResultRootAlive = $Result.LastResultRootAlive; Attempt = $Result.Attempt; Detail = $Result.Detail
    }
  }
  $Summary | Export-Csv -LiteralPath (Join-Path $Output 'summary.csv') -NoTypeInformation
}
$Summary | Format-Table Family, Status, WarmSamples, MedianWarmMs, MedianWarmAllocatedBytes, PostGcManagedBytes
