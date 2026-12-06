#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
Compare standalone branch-state kernels on one trace on Windows.
.DESCRIPTION
Each fresh child reports completion before waiting on stdin. Snapshot the OS
high-water counters while its handle and address space are still live. Time to
the report includes startup, parsing, replay and output. KernelMs excludes I/O.
.PARAMETER Engine
Display name to standalone executable path. Build with release optimizations.
.PARAMETER Trace
One tab-separated replay input produced by the capture script or a synthetic control.
.PARAMETER OutputDirectory
New evidence directory for this trace. Existing runs are never overwritten.
.PARAMETER Iterations
Replay count per child process. Use 1 to measure cold startup separately.
.PARAMETER Rounds
Number of measurement batches per engine and design. Orders rotate between rounds.
.PARAMETER Concurrency
Children per batch. With two children, sample aggregate current private commit and working set approximately every 5 ms. Completed children wait until both report.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][hashtable]$Engine,
  [Parameter(Mandatory)][string]$Trace,
  [Parameter(Mandatory)][string]$OutputDirectory,
  [ValidateRange(1, 100000)][int]$Iterations = 100,
  [ValidateRange(1, 100)][int]$Rounds = 3,
  [ValidateRange(1, 2)][int]$Concurrency = 1
)

$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'Peak private commit and peak working set in this comparison use Windows process counters.' }
if ($Engine.Count -lt 1) { throw 'Supply at least one executable.' }
$source = (Get-Item -LiteralPath $Trace).FullName
$variants = @(foreach ($label in ($Engine.Keys | Sort-Object)) {
    $path = (Get-Item -LiteralPath $Engine[$label]).FullName
    foreach ($design in 'eager', 'shared') { @{ Label = $label; Path = $path; Design = $design } }
  })
$dir = (New-Item -Path $OutputDirectory -ItemType Directory).FullName
$reference = Join-Path $dir 'expected.tsv'
& (Join-Path $PSScriptRoot 'Write-ReplayOracle.ps1') -Trace $source -OutputFile $reference
$expectedHash = (Get-FileHash -LiteralPath $reference).Hash
$inputHash = (Get-FileHash -LiteralPath $source).Hash
$results = [Collections.Generic.List[object]]::new()

for ($round = 0; $round -lt $Rounds; $round++) {
  for ($i = 0; $i -lt $variants.Count; $i++) {
    $variant = $variants[($i + $round) % $variants.Count]
    $children = [Collections.Generic.List[object]]::new()
    $sampledPrivate = $sampledWorking = 0L
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
      for ($n = 0; $n -lt $Concurrency; $n++) {
        $output = Join-Path $dir "result-$round-$i-$n.tsv"
        $start = [Diagnostics.ProcessStartInfo]::new($variant.Path)
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
        foreach ($argValue in $source, $variant.Design, $Iterations, $output) { $start.ArgumentList.Add([string]$argValue) }
        $start.Environment['DUMPLINGS_BENCH_WAIT'] = '1'
        $proc = [Diagnostics.Process]::Start($start)
        $children.Add(@{ Process = $proc; Report = $proc.StandardOutput.ReadLineAsync(); ErrorText = $proc.StandardError.ReadToEndAsync(); Output = $output })
      }
      if ($Concurrency -gt 1) {
        do {
          $active = $false
          $privateBytes = $workingBytes = 0L
          foreach ($child in $children) {
            $proc = $child.Process
            if (-not $child.Report.IsCompleted) { $active = $true }
            $proc.Refresh()
            if (-not $proc.HasExited) {
              $privateBytes += $proc.PrivateMemorySize64
              $workingBytes += $proc.WorkingSet64
            }
          }
          $sampledPrivate = [Math]::Max($sampledPrivate, $privateBytes)
          $sampledWorking = [Math]::Max($sampledWorking, $workingBytes)
          if ($timer.Elapsed.TotalMinutes -gt 5) { throw 'Timed out waiting for concurrent reports.' }
          if ($active) { [Threading.Thread]::Sleep(5) }
        } while ($active)
      }
      foreach ($child in $children) {
        $child.Line = $child.Report.WaitAsync([TimeSpan]::FromMinutes(5)).GetAwaiter().GetResult()
        if (-not $child.Line) { throw "$($variant.Label) did not report completion: $($child.ErrorText.GetAwaiter().GetResult())" }
      }
      $timer.Stop()
      foreach ($child in $children) {
        $proc = $child.Process
        $proc.Refresh()
        $cpu = $proc.TotalProcessorTime.TotalMilliseconds
        $peakWorking = $proc.PeakWorkingSet64
        $peakPrivate = $proc.PeakPagedMemorySize64
        $proc.StandardInput.WriteLine()
        $proc.StandardInput.Close()
        if (-not $proc.WaitForExit(30000)) { throw 'Child did not exit after measurement.' }
        if ($proc.ExitCode -ne 0) { throw "$($variant.Label) failed: $($child.ErrorText.GetAwaiter().GetResult())" }
        $metrics = $child.Line | ConvertFrom-Json
        if ($metrics.Runs -ne $Iterations -or $metrics.Events -le 0 -or $null -eq $metrics.KernelMs -or $peakWorking -le 0 -or $peakPrivate -le 0) { throw "Missing or invalid metrics: $($child.Line)" }
        $actualHash = (Get-FileHash -LiteralPath $child.Output).Hash
        if ($actualHash -cne $expectedHash) { throw "Incorrect merge or final evidence for $($variant.Label)/$($variant.Design): $($child.Output)" }
        $results.Add([pscustomobject]@{
            Engine = $variant.Label; Design = $variant.Design; Round = $round + 1; ConcurrentChildren = $Concurrency
            Runs = $Iterations; EventsPerRun = $metrics.Events; CpuMs = $cpu; BatchToReportMs = $timer.Elapsed.TotalMilliseconds; KernelMs = $metrics.KernelMs
            PeakWorkingSetBytes = $peakWorking; PeakPrivateCommitBytes = $peakPrivate
            SampledBatchPrivatePeakBytes = if ($Concurrency -gt 1) { $sampledPrivate }
            SampledBatchWorkingPeakBytes = if ($Concurrency -gt 1) { $sampledWorking }
            InputSha256 = $inputHash; OutputSha256 = $actualHash
          })
      }
    } finally {
      foreach ($child in $children) {
        $proc = $child.Process
        if (-not $proc.HasExited) { $proc.Kill($true); $proc.WaitForExit() }
        $proc.Dispose()
      }
    }
  }
}
$results | Export-Csv -LiteralPath (Join-Path $dir 'measurements.csv') -NoTypeInformation
$results
