#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [Parameter(Mandatory)][ValidateSet('Stock', 'Shared')][string]$Mode,
  [Parameter(Mandatory)][string]$Manifest,
  [Parameter(Mandatory)][string]$Path,
  [Parameter(Mandatory)][string]$Work,
  [ValidateRange(1, 8)][int]$Concurrency = 4
)

$ErrorActionPreference = 'Stop'
$spec = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Fixture.psd1')
$tmp = (New-Item -Path (Join-Path $Work 'tmp') -ItemType Directory).FullName
$env:TEMP = $env:TMP = $tmp
$archive = Join-Path $tmp 'payload.zip'
$outputRoot = (New-Item -Path (Join-Path $Work 'files') -ItemType Directory).FullName
Add-Type -TypeDefinition @'
public static class Install4jSpoolAudit
{
    public static readonly object Gate = new();
    public static string Archive, Fixture;
    public static long Offset, CompressedBytes, DecodedBytes;
    public static int Builds;
}
'@
[Install4jSpoolAudit]::Archive = $archive
[Install4jSpoolAudit]::Fixture = $Path
[Install4jSpoolAudit]::CompressedBytes = $spec.CompressedBytes
[Install4jSpoolAudit]::DecodedBytes = $spec.DecodedBytes

$manifestModule = Import-Module -Name $Manifest -PassThru
$descriptor = & $manifestModule.ExportedCommands['New-NativeInstallerFamilyPlugin']
$info = & $descriptor.Operations.Inspect $Path @{}
$route = $info.PayloadRoute
if ($route -cne 'LzmaZipContent' -or $info.FormatGeneration -ne 13) { throw 'Expected an Install4j 13 solid payload.' }
$entry = @($info.EmbeddedFileTables.Entries | Where-Object Name -ceq '0.dat')
$route = $info.PayloadRoute
if ($route -cne 'LzmaZipContent' -or $info.FormatGeneration -ne 13 -or $info.Architecture -ne 'x64' -or
  $entry.Count -ne 1 -or $entry[0].Length -ne $spec.CompressedBytes) { throw 'The fixture route changed.' }
[Install4jSpoolAudit]::Offset = $entry[0].Offset
$source = [IO.File]::OpenRead($Path)
try {
  $source.Position = $entry[0].Offset
  $header = [byte[]]::new(13)
  $source.ReadExactly($header)
  if ([Convert]::ToHexString($header) -cne $spec.HeaderHex) { throw 'The fixture LZMA header changed.' }
} finally { $source.Dispose() }
$info = $entry = $descriptor = $null

$barrier = [Threading.Barrier]::new($Concurrency)
$begin = Join-Path $Work 'begin'
$end = Join-Path $Work 'end'
$process = [Diagnostics.Process]::GetCurrentProcess()
$baseline = $process.PrivateMemorySize64
$allocated = [GC]::GetTotalAllocatedBytes($true)
$null = New-Item -Path $begin -ItemType File
$wall = [Diagnostics.Stopwatch]::StartNew()
try {
  $jobs = @(1..$Concurrency | ForEach-Object -ThrottleLimit $Concurrency -Parallel {
      $ErrorActionPreference = 'Stop'
      $job = $_
      $manifestModule = Import-Module -Name $using:Manifest -PassThru
      $descriptor = & $manifestModule.ExportedCommands['New-NativeInstallerFamilyPlugin']
      $gate = $using:barrier
      $spec = $using:spec
      $dest = Join-Path $using:outputRoot "job-$job"
      if (!$gate.SignalAndWait([TimeSpan]::FromSeconds(60))) { throw 'A benchmark worker did not reach the start barrier.' }
      $timer = [Diagnostics.Stopwatch]::StartNew()
      $outputs = @(& $descriptor.Operations.Expand $using:Path @{
          DestinationPath = $dest; Name = $spec.Member; MaximumExpandedBytes = 192MB; CollisionAction = 'Error'
        })
      $timer.Stop()
      $files = @(Get-ChildItem -LiteralPath $dest -Recurse -File)
      if ($outputs.Count -ne 1 -or $files.Count -ne 1) { throw "Worker $job did not select exactly one file." }
      $file = $files[0]
      $relative = [IO.Path]::GetRelativePath($dest, $file.FullName).Replace('\', '/')
      $hash = (Get-FileHash -LiteralPath $file.FullName).Hash
      if ($relative -cne $spec.Member -or $file.Length -ne $spec.MemberBytes -or $hash -cne $spec.MemberSha256) {
        throw "Worker $job has different output: $relative, $($file.Length), $hash"
      }
      [pscustomobject]@{ Job = $job; Path = $relative; Length = $file.Length; Sha256 = $hash; ElapsedMs = $timer.Elapsed.TotalMilliseconds }
    })
  if ($jobs.Count -ne $Concurrency) { throw 'Missing benchmark worker results.' }
  if ($Mode -eq 'Shared' -and ([Install4jSpoolAudit]::Builds -ne 1 -or (Get-Item -LiteralPath $archive).Length -ne $spec.DecodedBytes)) {
    throw 'The shared stage did not materialize exactly one archive at the expected length.'
  }
} finally {
  $barrier.Dispose()
  if ([IO.File]::Exists($archive)) { [IO.File]::Delete($archive) }
  $wall.Stop()
  $null = New-Item -Path $end -ItemType File
}

$process.Refresh()
[ordered]@{
  Mode = $Mode; Concurrency = $Concurrency; WallMilliseconds = $wall.Elapsed.TotalMilliseconds
  PrivateBaselineBytes = $baseline; PrivateEndBytes = $process.PrivateMemorySize64
  AllocatedBytes            = [GC]::GetTotalAllocatedBytes($true) - $allocated
  ExpectedSpoolBytesWritten = $spec.DecodedBytes * ($Mode -eq 'Shared' ? 1 : $Concurrency)
  EndTempFiles              = @(Get-ChildItem -LiteralPath $tmp -File -Recurse).Count
  SharedBuilds              = [Install4jSpoolAudit]::Builds
  Jobs                      = @($jobs | Sort-Object Job)
  PowerShell                = [string]$PSVersionTable.PSVersion
  Framework                 = [Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
  PayloadRoute = $route; HeaderHex = [Convert]::ToHexString($header)
} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Work 'batch.json')
$process.Dispose()
