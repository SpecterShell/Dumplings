#Requires -Version 7.4
<#
.SYNOPSIS
  Measure retention after repeated static GetInfo calls on pinned installer fixtures.
.PARAMETER OutputDirectory
  Fresh directory for the frozen stage, raw per-parse JSONL and summary.
.PARAMETER FixtureRoot
  Existing fixture cache. The harness never downloads inputs.
.PARAMETER Fixture
  Ordered IDs from Fixtures.psd1.
.PARAMETER Mode
  Plugin adapter or reusable native runspace control.
.PARAMETER Policy
  Natural or full-GC observation. Each mode and policy gets a separate host.
.PARAMETER Passes
  Number of recorded comparison passes after warmup.
.PARAMETER WarmupPasses
  Number of comparable passes marked as warmup in the trace.
.PARAMETER GcDumpTool
  Optional path to a trusted dotnet-gcdump executable. FullGc-only runs with
  a warmup can record managed type snapshots after warmup and after the last parse.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$OutputDirectory,
  [string]$FixtureRoot,
  [string[]]$Fixture = @('BongoCat', 'Browser115', 'QtOnline', 'Loot'),
  [ValidateSet('Plugin', 'ReusedSession')][string[]]$Mode = @('Plugin', 'ReusedSession'),
  [ValidateSet('Natural', 'FullGc')][string[]]$Policy = @('Natural', 'FullGc'),
  [ValidateRange(2, 200)][int]$Passes = 4,
  [ValidateRange(0, 5)][int]$WarmupPasses = 1,
  [string]$GcDumpTool
)

$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'The parser-memory harness currently supports Windows.' }
$Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
. (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
if (-not $FixtureRoot) { $FixtureRoot = Get-DumplingsTestFixtureRoot }
$FixtureDirectory = Get-Item -LiteralPath $FixtureRoot
if ($FixtureDirectory -isnot [IO.DirectoryInfo]) { throw 'FixtureRoot must be a filesystem directory.' }
$FixtureRoot = $FixtureDirectory.FullName
if ($GcDumpTool) {
  if ($Policy.Count -ne 1 -or $Policy[0] -ne 'FullGc' -or $WarmupPasses -lt 1) {
    throw 'GcDumpTool requires -Policy FullGc and at least one warmup pass.'
  }
  $DumpCommand = Get-Item -LiteralPath $GcDumpTool
  if ($DumpCommand -isnot [IO.FileInfo] -or $DumpCommand.Name -ine 'dotnet-gcdump.exe') {
    throw 'GcDumpTool must refer to a trusted dotnet-gcdump.exe.'
  }
  $GcDumpTool = $DumpCommand.FullName
}
$Catalog = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Fixtures.psd1')
if (-not $Fixture -or -not $Mode -or -not $Policy -or @($Fixture | Select-Object -Unique).Count -ne $Fixture.Count -or
  @($Mode | Select-Object -Unique).Count -ne $Mode.Count -or @($Policy | Select-Object -Unique).Count -ne $Policy.Count) {
  throw 'Fixture, Mode and Policy must each contain nonempty, unique selections.'
}
$Cases = @(foreach ($Id in $Fixture) {
    $Case = $Catalog[$Id]
    if (-not $Case) { throw "Unknown pinned fixture: $Id" }
    $Path = Join-Path $FixtureRoot $Case.RelativePath
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing offline fixture: $Path" }
    $File = Get-Item -LiteralPath $Path
    $Hash = (Get-FileHash -LiteralPath $File.FullName).Hash
    if ($Hash -ne $Case.Sha256) { throw "Fixture SHA-256 mismatch: $($File.FullName); expected $($Case.Sha256), got $Hash" }
    [ordered]@{
      Id = $Id; Family = $Case.Family; RelativePath = $Case.RelativePath; Path = $File.FullName
      Sha256 = $Hash; FileBytes = $File.Length; Architecture = $Case.Architecture
    }
  })

$Provider = $Drive = $null
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory, [ref]$Provider, [ref]$Drive)
if ($Provider.Name -ne 'FileSystem') { throw 'OutputDirectory must be a filesystem directory.' }
if (Test-Path -LiteralPath $Out) { throw "Expected a fresh output directory: $Out" }
$null = New-Item -Path $Out -ItemType Directory
$Ids = @($Cases.Family | Select-Object -Unique | ForEach-Object { "Installer.$_.InProcess" })
$Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $Out 'stage') -Plugin $Ids
$Pwsh = [Environment]::ProcessPath
$StageFiles = @(foreach ($File in (Get-ChildItem -LiteralPath $Stage.FullName -Recurse -File | Sort-Object FullName)) {
    [ordered]@{ Path = [IO.Path]::GetRelativePath($Stage.FullName, $File.FullName); Sha256 = (Get-FileHash -LiteralPath $File.FullName).Hash }
  })
[ordered]@{
  StartedUtc = [datetime]::UtcNow.ToString('o'); PowerShellVersion = [string]$PSVersionTable.PSVersion
  PowerShellPath = $Pwsh; Runtime = [Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
  OS = [Runtime.InteropServices.RuntimeInformation]::OSDescription; IsServerGc = [Runtime.GCSettings]::IsServerGC
  ProcessorCount = [Environment]::ProcessorCount; Cases = $Cases; Modes = $Mode; Policies = $Policy
  Passes = $Passes; WarmupPasses = $WarmupPasses
  GcDumpTool = $GcDumpTool; StageFiles = $StageFiles
} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Out 'run.json')

foreach ($Route in $Mode) {
  foreach ($CollectionPolicy in $Policy) {
    Write-Information "Measuring $Route/$CollectionPolicy" -InformationAction Continue
    & $Pwsh -NoLogo -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Invoke-ParserMemoryHost.ps1') -RunDirectory $Out -Mode $Route -Policy $CollectionPolicy
    if ($LASTEXITCODE -ne 0) { throw "Measurement failed for $Route/$CollectionPolicy. See $Out for partial traces." }
  }
}
& (Join-Path $PSScriptRoot 'Get-ParserMemorySummary.ps1') -RunDirectory $Out
Get-Item -LiteralPath $Out
