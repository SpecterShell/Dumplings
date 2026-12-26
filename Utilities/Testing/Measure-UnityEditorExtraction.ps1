#Requires -Version 7.6
<#
.SYNOPSIS
  Measure the phases of a selected non-solid NSIS extraction in one fresh pwsh process.
.PARAMETER InstallerPath
  Path to the pinned Unity Editor 2022.3.62f1 installer. No executable is launched.
.PARAMETER OutputDirectory
  New directory for this trial's selected payload and measurements.json.
.PARAMETER ParserRoot
  PackageModule directory or frozen copy containing the NSIS and Toolkit plugins.
.PARAMETER CollectRetainedHeap
  Collect the managed heap after each phase, outside its measured interval.
  Compare these samples separately from natural-GC timing runs.
#>
param (
  [Parameter(Mandatory)][string]$InstallerPath,
  [Parameter(Mandatory)][string]$OutputDirectory,
  [string]$ParserRoot = (Join-Path $PSScriptRoot '../../Modules/Dumplings.Plugins'),
  [switch]$CollectRetainedHeap
)

$ErrorActionPreference = 'Stop'
$FixtureSha256 = 'DE6959591114820F1A40032B87B7AF912B48851576325A754725FB5D484DD77B'
$InstallerPath = (Get-Item -LiteralPath $InstallerPath).FullName
$null = . (Join-Path $PSScriptRoot '../../Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
if ((Get-Item -LiteralPath $InstallerPath).Length -ne 3696796104L -or
  !(Test-DumplingsTestFixtureCacheEntry -Path $InstallerPath -Sha256 $FixtureSha256)) {
  throw 'Expected the pinned Unity Editor 2022.3.62f1 installer.'
}
$OutputDirectory = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
if ($CollectRetainedHeap) {
  Add-Type -LiteralPath (Join-Path $PSScriptRoot 'parser-memory/MemorySampler.cs')
  [Dumplings.Testing.ParserMemory.Sampler]::Collect()
  $RetainedBefore = [GC]::GetTotalMemory($false)
}
$Module = Import-Module (Resolve-Path -LiteralPath (Join-Path $ParserRoot 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSIS.psm1')).Path -Force -PassThru
$Report = & $Module {
  param ($Path, $Destination, $CollectRetainedHeap)
  $Phases = [ordered]@{}
  if ($CollectRetainedHeap) {
    [Dumplings.Testing.ParserMemory.Sampler]::Collect()
    $RetainedAfterImport = [GC]::GetTotalMemory($false)
  }
  $Clock = [Diagnostics.Stopwatch]::StartNew()
  $Mark = [GC]::GetTotalAllocatedBytes($true)
  # Dot-source each checkpoint so its allocation baseline is visible to the next one.
  $Checkpoint = {
    param ($Phase)
    $Ms = $Clock.Elapsed.TotalMilliseconds
    $Allocated = [GC]::GetTotalAllocatedBytes($true)
    $Phases[$Phase] = [ordered]@{ Milliseconds = $Ms; AllocatedBytes = $Allocated - $Mark }
    if ($CollectRetainedHeap) {
      [Dumplings.Testing.ParserMemory.Sampler]::Collect()
      $Phases[$Phase].RetainedManagedBytes = [GC]::GetTotalMemory($false)
    }
    $Mark = [GC]::GetTotalAllocatedBytes($true)
    $Clock.Restart()
  }

  $Context = Get-NSISFormatContext -Path $Path
  $Format = ConvertTo-NSISFormatInfo -Context $Context
  if (!$Format.IsSupported -or $Context.HeaderData.IsSolid -or $Context.HeaderData.HasExternalFile) { throw 'Expected supported embedded non-solid records.' }
  . $Checkpoint 'DecodeFormat'
  $Initialized = Initialize-NSISState -FormatContext $Context
  . $Checkpoint 'InitializeCatalog'
  $Selected = @(Get-NSISPayloadEntries -State $Initialized.State -HeaderData $Context.HeaderData -Name 'AccessControl.dll')
  . $Checkpoint 'SelectFilenames'
  $Mapped = @(New-NSISExtractionOutputMap -Payload $Selected -DestinationPath $Destination -CollisionAction Skip)
  . $Checkpoint 'MapOutputs'
  $Stream = [IO.File]::OpenRead($Path)
  try {
    $Files = @(Expand-NSISNonSolidPayloads -Stream $Stream -HeaderData $Context.HeaderData -Payload $Mapped -MaximumExpandedBytes 12288)
  } finally { $Stream.Dispose() }
  . $Checkpoint 'ReadAndWritePayload'

  if ($Selected.Count -ne 2 -or $Mapped.Count -ne 1 -or $Selected[0].DataOffset -ne 0 -or $Selected[1].DataOffset -ne 0) { throw 'Expected two aliases of the first embedded record and one collision-resolved output.' }
  $Hash = if ($Files.Count -eq 1) { (Get-FileHash -LiteralPath $Files[0].FullName).Hash }
  if ($Hash -cne 'ED4054FA42CAF43DA96C6284103C457A0EBFEB58B68A7849D03BC5BAE70FEDD9' -or $Files[0].Name -cne 'AccessControl.dll' -or $Files[0].Length -ne 12288) { throw 'Selected payload differs from the pinned DLL.' }
  [ordered]@{ PowerShell = "$($PSVersionTable.PSVersion)"; Phases = $Phases; Commands = $Initialized.State.Entries.Count; Selected = $Selected.Count; Outputs = $Files.Count; Sha256 = $Hash
    Profile = $Format.CatalogProfileId; RetainedManagedAfterImportBytes = $RetainedAfterImport
    Selection = @($Selected | Select-Object SourcePath, ArchivePath, RelativePath, DataOffset, DataSource, TimeLow, TimeHigh, Crc32)
  }
} $InstallerPath $OutputDirectory $CollectRetainedHeap
if ($CollectRetainedHeap) {
  [Dumplings.Testing.ParserMemory.Sampler]::Collect()
  $Report.RetainedManagedBeforeImportBytes = $RetainedBefore
  $Report.RetainedManagedAfterReleaseBytes = [GC]::GetTotalMemory($false)
}
$Report.FixtureSha256 = $FixtureSha256
$Report.FixtureBytes = (Get-Item -LiteralPath $InstallerPath).Length
$Report.LifetimePeakWorkingSetBytes = (Get-Process -Id $PID).PeakWorkingSet64
$Report.ParserSourceSha256 = [ordered]@{}
foreach ($Name in 'NSIS.psm1', 'NSISFormat.psm1', 'NSISSimulation.psm1', 'NSISSimulation.State.ps1', 'NSISSimulation.Runtime.ps1', 'NSISSimulation.Projection.ps1', 'NSISFormatCatalog.psd1') {
  $SourceFile = Join-Path $Module.ModuleBase $Name
  if (Test-Path -LiteralPath $SourceFile -PathType Leaf) {
    $Report.ParserSourceSha256[$Name] = (Get-FileHash -LiteralPath $SourceFile).Hash
  }
}
$ManagedSource = Join-Path $Module.ModuleBase '../../Assets/Source/NSIS/NsisStringReader.cs'
if (Test-Path -LiteralPath $ManagedSource -PathType Leaf) { $Report.ParserSourceSha256['NsisStringReader.cs'] = (Get-FileHash -LiteralPath $ManagedSource).Hash }
$Report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $OutputDirectory 'measurements.json')
$Report.Phases.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Phase = $_.Key; Seconds = $_.Value.Milliseconds / 1000; MiB = $_.Value.AllocatedBytes / 1MB } }
