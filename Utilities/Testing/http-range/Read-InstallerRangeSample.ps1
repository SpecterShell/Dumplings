#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Config,
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][ValidateSet('Baseline', 'Candidate')][string]$Side
)

$ErrorActionPreference = 'Stop'
$env:DUMPLINGS_TEST_OFFLINE = '1'
$Run = Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json -AsHashtable
$Output = Split-Path -Path $Config -Parent
$FamilyIds = @{ MSI = 'Installer.MSI.InProcess'; MSIX = 'Installer.MSIX'; Wise = 'Installer.Wise' }
$Descriptors = @{}
$ModuleHashes = [ordered]@{}
$Ids = @($Run.Plugins)
if ($Side -eq 'Candidate' -and 'Installer.MSI.InProcess' -in $Ids) { $Ids += 'Installer.MSI' }
if ($Side -eq 'Candidate' -and $Run.Loopback) { $Ids += 'WinGet.Download' }
foreach ($Id in $Ids) {
  $Root = Join-Path $Stage "Modules/$Id"
  $ModuleHashes[$Id] = [ordered]@{}
  foreach ($File in Get-ChildItem -LiteralPath $Root -Recurse -File | Sort-Object FullName) {
    $ModuleHashes[$Id][[IO.Path]::GetRelativePath($Root, $File.FullName).Replace('\', '/')] = (Get-FileHash -LiteralPath $File.FullName).Hash
  }
  if ($Id -eq 'Installer.MSI') {
    $PartialModule = Import-Module -Name "$Root/Libraries/Installers/MSIPartial.psm1" -Scope Local -PassThru -DisableNameChecking
    $MsiPartial = $PartialModule.ExportedFunctions['Get-MsiPartialInfo']
  } elseif ($Id -eq 'WinGet.Download') {
    . "$PSScriptRoot/../../../Modules/Dumplings.Plugins/Tests/Support/MsixHttpRangeTestServer.ps1"
    Import-Module -Name "$Root/Libraries/WinGet/WinGetDownload.psm1" -Scope Local -DisableNameChecking
  } else {
    $Module = Import-Module -Name "$Root/$Id.psd1" -Scope Local -PassThru -DisableNameChecking
    $Descriptors[$Id] = & $Module.ExportedCommands[$Module.PrivateData.DumplingsInstallerPlugin.Factory]
  }
}

function Get-ResultHash([AllowEmptyString()][string]$Text) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text)))
}

function Read-InspectResult($Descriptor, [string]$Path, [bool]$Unsigned) {
  try { $Value = & $Descriptor.Operations.Inspect $Path @{} }
  catch {
    $Message = $_.Exception.GetBaseException().Message
    if (!$Unsigned -or $Message -cne 'The AppxSignature.p7x file does not exist in the package') { throw }
    return [ordered]@{ Status = 'UnsignedRejected'; Value = $Message }
  }
  if (!$Value -or $Value -is [array]) { throw "Expected one inspection record: $Path" }
  [ordered]@{ Status = 'Success'; Value = $Value }
}

if ('Installer.MSIX' -in $Run.Plugins) {
  $Root = Join-Path $Stage 'Modules/Installer.MSIX'
  $Spec = (Import-PowerShellDataFile -LiteralPath "$Root/Installer.MSIX.psd1").PrivateData.NativeParser
  foreach ($Dependency in $Spec.Imports) { Import-Module -Name (Join-Path $Root $Dependency) -Scope Local -DisableNameChecking }
  $MSIX = (Import-Module -Name "$Root/Libraries/Installers/MSIX.psm1" -Scope Local -PassThru -DisableNameChecking).ExportedFunctions
  if ($Side -eq 'Candidate' -and !$MSIX['Get-MSIXTopLevelInfo']) { throw 'Candidate stage does not export Get-MSIXTopLevelInfo.' }
}
if ($Side -eq 'Candidate') { Add-Type -Path "$PSScriptRoot/ReadTrace.cs" }

function Measure-MetadataStream([IO.Stream]$Stream, [long]$Length, $Expected, [string]$Family) {
  try {
    if ($Stream.Length -ne $Length) { throw 'The range stream length does not match the pinned local fixture.' }
    $Stream.Position = 13
    $Trace = [Dumplings.Experiments.ReadTrace]::new($Stream)
    try {
      if ($Family -eq 'MSIX') {
        $Result = & $MSIX['Get-MSIXTopLevelInfo'] -Stream $Trace
        $Parity = $Result.PackageKind -ceq $Expected.PackageKind -and $Result.ManifestPath -ceq $Expected.ManifestPath -and
        $Result.Manifest.OuterXml -ceq $Expected.ManifestXml -and $Result.SignatureSha256 -ceq $Expected.SignatureSha256
        $Logical = $Result.ArchiveBytesRead
        $Status = 'Complete'
      } else {
        $Result = & $MsiPartial -Stream $Trace
        $Metadata = $Result.Metadata
        $Parity = $Result.Status -ceq 'Complete' -and $Result.EvidenceOnly -and $Metadata.ProductCode -ceq $Expected.ProductCode -and
        $Metadata.UpgradeCode -ceq $Expected.UpgradeCode -and $Metadata.ProductName -ceq $Expected.DisplayName -and
        $Metadata.ProductVersion -ceq $Expected.DisplayVersion -and $Metadata.Manufacturer -ceq $Expected.Publisher -and
        $Metadata.AllUsers -ceq $Expected.AllUsers
        $Logical = $Result.BytesRead
        $Status = $Result.Status
      }
    } finally { $Trace.Dispose() }
    $PageSize = [Dumplings.Experiments.ReadTrace]::PageSize
    $PageBytes = 0L
    foreach ($Page in $Trace.Pages) { $PageBytes += [Math]::Min($PageSize, $Length - $Page * $PageSize) }
    [ordered]@{
      Parity = $Parity -and $Stream.CanRead -and $Stream.Position -eq 13
      Status = $Status; Reason = $Result.Reason; Diagnostic = $Result.Diagnostic
      LogicalBytes = $Logical; PageSize = $PageSize; PageBytes = $PageBytes; Pages = @($Trace.Pages)
    }
  } finally { $Stream.Dispose() }
}

$Process = [Diagnostics.Process]::GetCurrentProcess()
try {
  $Cases = @(foreach ($Fixture in $Run.Cases) {
      $Descriptor = $Descriptors[$FamilyIds[$Fixture.Family]]
      $Probe = & $Descriptor.Probe $Fixture.Path
      if ($Probe.Applicability -cne 'match') { throw "Fixture did not match $($Fixture.Family): $($Fixture.RelativePath)" }
      $Outer = $Partial = $Nested = $null
      if ($Fixture.Family -eq 'MSIX') {
        $Layout = & $MSIX['Get-MSIXPackageLayout'] -Path $Fixture.Path
        [xml]$Manifest = & $MSIX['Get-MSIXManifest'] -Path $Fixture.Path
        $Outer = [ordered]@{
          PackageKind = $Layout.PackageKind; ManifestPath = $Layout.ManifestPath; ManifestXml = $Manifest.OuterXml
          SignatureSha256 = if ($Layout.HasSignature) { & $MSIX['Get-MSIXSignatureHash'] -Path $Fixture.Path }
        }
      }
      $Inspect = $InspectHash = $null
      $Samples = @(for ($Pass = 0; $Pass -le $Run.WarmSamples; $Pass++) {
          $Cpu = $Process.TotalProcessorTime
          $Allocated = [GC]::GetTotalAllocatedBytes($true)
          $Clock = [Diagnostics.Stopwatch]::StartNew()
          $Value = Read-InspectResult $Descriptor $Fixture.Path ($Outer -and !$Outer.SignatureSha256)
          $Clock.Stop()
          $Bytes = [GC]::GetTotalAllocatedBytes($true) - $Allocated
          $Process.Refresh()
          $CpuMs = ($Process.TotalProcessorTime - $Cpu).TotalMilliseconds
          $Hash = Get-ResultHash (ConvertTo-Json -InputObject $Value -Depth 100 -Compress -WarningAction Stop)
          if ($Pass -eq 0) { $Inspect = $Value; $InspectHash = $Hash }
          elseif ($Hash -cne $InspectHash) { throw "Inspection changed on repeat: $($Fixture.RelativePath)" }
          [ordered]@{ Pass = $Pass; Milliseconds = $Clock.Elapsed.TotalMilliseconds; CpuMilliseconds = $CpuMs; ManagedAllocatedBytes = $Bytes }
        })
      if ($Side -eq 'Candidate' -and $Fixture.Family -in 'MSIX', 'MSI') {
        $Expected = $Outer ?? $Inspect.Value
        $Partial = Measure-MetadataStream ([IO.File]::OpenRead($Fixture.Path)) $Fixture.Length $Expected $Fixture.Family
        if ($Run.RangeStreamFactory) {
          $Remote = & $Run.RangeStreamFactory (Get-Item -LiteralPath $Fixture.Path)
          if ($Remote -isnot [IO.Stream] -or !$Remote.CanRead -or !$Remote.CanSeek) { throw 'RangeStreamFactory must return one readable, seekable Stream.' }
          $Partial.Transport = Measure-MetadataStream $Remote $Fixture.Length $Expected $Fixture.Family
          $Partial.Parity = $Partial.Parity -and $Partial.Transport.Parity
        } elseif ($Run.Loopback) {
          $Server = Start-MSIXHttpTestServer -Path $Fixture.Path
          try {
            $Remote = New-WinGetHttpRangeStream -Uri $Server.Uri
            $Partial.Transport = Measure-MetadataStream $Remote $Fixture.Length $Expected $Fixture.Family
          } finally { Stop-MSIXHttpTestServer $Server }
          $Requests = @($Server.Requests.ToArray())
          $Partial.Transport.Requests = $Requests.Count
          $Partial.Transport.BodyBytes = ($Requests | Measure-Object -Property BodyBytes -Sum).Sum
          $Partial.Transport.StatusCodes = @($Requests.Status | Sort-Object -Unique)
          $Partial.Parity = $Partial.Parity -and $Partial.Transport.Parity -and $Requests.Count -gt 0 -and
          $Partial.Transport.BodyBytes -gt 0 -and $Partial.Transport.BodyBytes -lt $Fixture.Length -and
          $Partial.Transport.StatusCodes.Count -eq 1 -and $Partial.Transport.StatusCodes[0] -ceq '206 Partial Content'
        }
      }
      if ($Fixture.Family -eq 'Wise') {
        $PayloadPath = Join-Path $Run.Scratch 'nested.msi'
        try {
          $Payload = & $Descriptor.Operations.Expand $Fixture.Path @{ DestinationPath = $PayloadPath; CollisionAction = 'Error' }
          if ($Payload -isnot [IO.FileInfo] -or $Payload.FullName -cne $PayloadPath) { throw 'Expected one selected nested MSI at the requested path.' }
          $NestedInfo = (Read-InspectResult $Descriptors[$FamilyIds.MSI] $PayloadPath $false).Value
          if (!$NestedInfo.ProductCode -or $Inspect.Value.ProductCode -cne $NestedInfo.ProductCode -or $Inspect.Value.UpgradeCode -cne $NestedInfo.UpgradeCode) {
            throw "Nested MSI identity did not match the wrapper: $($Fixture.RelativePath)"
          }
          $Nested = [ordered]@{
            Length = $Payload.Length; Sha256 = (Get-FileHash -LiteralPath $PayloadPath).Hash
            Route = $Inspect.Value.ContainerRoute; ProductCode = $NestedInfo.ProductCode; UpgradeCode = $NestedInfo.UpgradeCode
          }
          if ($Side -eq 'Candidate') {
            $Partial = Measure-MetadataStream ([IO.File]::OpenRead($PayloadPath)) $Payload.Length $NestedInfo 'MSI'
          }
        } finally { if ([IO.File]::Exists($PayloadPath)) { [IO.File]::Delete($PayloadPath) } }
      }
      $Result = [ordered]@{ Probe = $Probe; Inspect = $Inspect; Outer = $Outer; NestedMsi = $Nested }
      [ordered]@{
        Fixture = $Fixture.RelativePath; Result = $Result
        ResultSha256 = Get-ResultHash (ConvertTo-Json -InputObject $Result -Depth 100 -Compress -WarningAction Stop)
        Samples = $Samples; Partial = $Partial
      }
    })
} finally { $Process.Dispose() }
[ordered]@{ Side = $Side; Modules = $ModuleHashes; Cases = $Cases } |
  ConvertTo-Json -Depth 100 -WarningAction Stop | Set-Content -LiteralPath "$Output/$Side.json"
