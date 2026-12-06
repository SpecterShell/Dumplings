#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$OutputDirectory,
  [ValidateRange(1, 8)][int[]]$Concurrency = @(1, 4),
  [ValidateRange(1, 8)][int]$Repeats = 3,
  [ValidateRange(20, 1000)][int]$SampleMilliseconds = 40
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
. (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
$path = Resolve-DumplingsTestFixturePath 'Builders/Install4j/13.2/OfficialInstaller/install4j_windows-x64_13_2.exe'
$spec = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Fixture.psd1')
$hash = (Get-FileHash -LiteralPath $path).Hash
if ($hash -cne $spec.Sha256) { throw "Fixture SHA-256 mismatch: $path" }
$out = (New-Item -Path $OutputDirectory -ItemType Directory).FullName
$stock = (& (Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $out 'stage-stock') -Plugin Installer.Install4j).FullName
$shared = Join-Path $out 'stage-shared'
Copy-Item -LiteralPath $stock -Destination $shared -Recurse
$moduleRoot = 'Modules/Installer.Install4j'
$parser = "$moduleRoot/Libraries/Installers/Install4j.psm1"
& (Join-Path $PSScriptRoot 'New-SharedSpoolParser.ps1') -Source (Join-Path $stock $parser) -Destination (Join-Path $shared $parser)
$stages = @{ Stock = $stock; Shared = $shared }
$fileSet = @(Get-ChildItem -LiteralPath $stock -Recurse -File)
$modified = @(foreach ($file in $fileSet) {
    $relative = [IO.Path]::GetRelativePath($stock, $file.FullName).Replace('\', '/')
    if ((Get-FileHash -LiteralPath $file.FullName).Hash -cne (Get-FileHash -LiteralPath (Join-Path $shared $relative)).Hash) { $relative }
  })
if ($modified.Count -ne 1 -or $modified[0] -cne $parser) { throw 'Unexpected difference between staged module trees.' }

[ordered]@{
  Fixture = $path; FixtureSha256 = $hash; FixtureSpec = $spec; SampleMilliseconds = $SampleMilliseconds
  ByteIdenticalStageFiles = $fileSet.Count - 1
  StagedParserHashes      = [ordered]@{
    Stock  = (Get-FileHash -LiteralPath (Join-Path $stock $parser)).Hash
    Shared = (Get-FileHash -LiteralPath (Join-Path $shared $parser)).Hash
  }
} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'configuration.json')

function Measure-TempTree([string]$Directory) {
  $bytes = 0L
  $files = 0
  if ([IO.Directory]::Exists($Directory)) {
    foreach ($path in [IO.Directory]::EnumerateFiles($Directory, '*', [IO.SearchOption]::AllDirectories)) {
      try {
        $bytes += [IO.FileInfo]::new($path).Length
        $files++
      } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
        # A completed extraction can delete its spool between enumerate and stat.
        continue
      }
    }
  }
  @($bytes, $files)
}

function Invoke-Benchmark([string]$Mode, [int]$Workers, [int]$Repeat) {
  $label = "$Mode-$Workers-$Repeat"
  $work = (New-Item -Path (Join-Path $out $label) -ItemType Directory).FullName
  $manifest = Join-Path $stages[$Mode] "$moduleRoot/Installer.Install4j.psd1"
  $psi = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
  foreach ($arg in '-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'Invoke-Batch.ps1'),
    '-Mode', $Mode, '-Manifest', $manifest, '-Path', $path, '-Work', $work, '-Concurrency', $Workers) {
    $psi.ArgumentList.Add([string]$arg)
  }
  $process = [Diagnostics.Process]::Start($psi)
  $standardOutput = $process.StandardOutput.ReadToEndAsync()
  $standardError = $process.StandardError.ReadToEndAsync()
  $trace = [IO.StreamWriter]::new((Join-Path $work 'samples.jsonl'))
  $timer = [Diagnostics.Stopwatch]::StartNew()
  $begin = Join-Path $work 'begin'
  $end = Join-Path $work 'end'
  $tmp = Join-Path $work 'tmp'
  $maxPrivate = $maxWorkingSet = $maxTemp = $sampleCount = 0L
  try {
    do {
      if ($timer.Elapsed.TotalSeconds -gt 240) {
        $process.Kill()
        throw "Timed out waiting for $label."
      }
      $process.Refresh()
      if ($process.HasExited) { break }
      $phase = if ([IO.File]::Exists($end)) { 'after' } elseif ([IO.File]::Exists($begin)) { 'batch' } else { 'startup' }
      $bytes, $count = Measure-TempTree $tmp
      try {
        $private = $process.PrivateMemorySize64
        $workingSet = $process.WorkingSet64
      } catch [InvalidOperationException] { break }
      if ($phase -eq 'batch') {
        $sampleCount++
        $maxPrivate = [Math]::Max($maxPrivate, $private)
        $maxWorkingSet = [Math]::Max($maxWorkingSet, $workingSet)
        $maxTemp = [Math]::Max($maxTemp, $bytes)
      }
      $trace.WriteLine((ConvertTo-Json -Compress -InputObject ([ordered]@{
              Ms = $timer.ElapsedMilliseconds; Phase = $phase; PrivateBytes = $private
              WorkingSetBytes = $workingSet; TempBytes = $bytes; TempFiles = $count
            })))
    } until ($process.WaitForExit($SampleMilliseconds))
    $process.WaitForExit()
    $standardOutput.GetAwaiter().GetResult() | Set-Content -LiteralPath (Join-Path $work 'stdout.log')
    $standardError.GetAwaiter().GetResult() | Set-Content -LiteralPath (Join-Path $work 'stderr.log')
    if ($process.ExitCode -ne 0) { throw "$label failed with exit code $($process.ExitCode); see $work." }
  } finally {
    $trace.Dispose()
    $process.Dispose()
  }
  $batch = Get-Content -LiteralPath (Join-Path $work 'batch.json') -Raw | ConvertFrom-Json -AsHashtable
  if ($batch.EndTempFiles -ne 0 -or $sampleCount -eq 0) { throw "$label has residual files or missing samples." }
  $batch.Label = $label
  $batch.PollingSamples = $sampleCount
  $batch.PeakPrivateBytes = $maxPrivate
  $batch.PeakPrivateDeltaBytes = $maxPrivate - $batch.PrivateBaselineBytes
  $batch.PeakWorkingSetBytes = $maxWorkingSet
  $batch.PeakTempBytesObserved = $maxTemp
  ConvertTo-Json -InputObject $batch -Depth 10 | Set-Content -LiteralPath (Join-Path $work 'summary.json')
  [pscustomobject]$batch
}

$rows = @(
  foreach ($workers in $Concurrency) {
    foreach ($repeat in 1..$Repeats) {
      $order = $repeat % 2 ? @('Stock', 'Shared') : @('Shared', 'Stock')
      foreach ($mode in $order) {
        Invoke-Benchmark -Mode $mode -Workers $workers -Repeat $repeat
      }
    }
  }
)
ConvertTo-Json -InputObject $rows -Depth 10 | Set-Content -LiteralPath (Join-Path $out 'summary.json')
$rows | Select-Object Label, WallMilliseconds, PeakPrivateBytes, PeakTempBytesObserved, ExpectedSpoolBytesWritten
