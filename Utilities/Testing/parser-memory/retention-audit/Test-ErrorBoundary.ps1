#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('Stock', 'CopyStreamRecord', 'CopyThrownRecord', 'ReplaceThrownException')][string]$Variant,
  [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
$out = (New-Item -Path $OutputDirectory -ItemType Directory).FullName
$plugins = Join-Path $repo 'Modules/Dumplings.Plugins/Plugins'
$toolkit = Join-Path $plugins 'Installer.Toolkit'
$infra = Join-Path $toolkit 'Assets/Source/InstallerInfrastructure'
$files = 'BinaryIO.cs', 'PatternSearch.cs', 'PEImageReader.cs' | ForEach-Object { Join-Path $infra $_ }
Add-Type -Path ($files + (Join-Path $PSScriptRoot 'Probe.cs'))

function Add-BoundaryObservation([string]$Original) {
  $invoke = '      $output = $shell.Invoke()'
  $stream = '      if ($shell.Streams.Error.Count) { $PSCmdlet.ThrowTerminatingError($shell.Streams.Error[0]) }'
  if (-not $Original.Contains($invoke) -or -not $Original.Contains($stream)) { throw 'Invoker statements changed.' }
  $instrumented = @'
      $returned = $false
      try {
        $output = $shell.Invoke()
        $returned = $true
      } finally {
        [Dumplings.RetentionAudit.Probe]::CountInvoke($returned, $shell.Streams.Error.Count)
      }
'@
  if ($Variant -in 'CopyThrownRecord', 'ReplaceThrownException') {
    $catch = @'
      } catch {
        $record = $_
        [Dumplings.RetentionAudit.Probe]::CountCaught(
          [object]::ReferenceEquals($record, $global:Error[0]) -or
          [object]::ReferenceEquals($record.Exception, $global:Error[0].Exception))
        $exception = $record.Exception
        $copy = [Management.Automation.ErrorRecord]::new(
          $exception, $record.FullyQualifiedErrorId, $record.CategoryInfo.Category, $record.TargetObject)
        if ($record.ErrorDetails) { $copy.ErrorDetails = $record.ErrorDetails }
        $PSCmdlet.ThrowTerminatingError($copy)
      } finally {
'@
    if ($Variant -eq 'ReplaceThrownException') {
      $catch = $catch.Replace('$exception = $record.Exception', '$exception = [InvalidOperationException]::new($record.Exception.Message)')
    }
    $instrumented = $instrumented.Replace('      } finally {', $catch)
  }
  $text = $Original.Replace($invoke, $instrumented.TrimEnd())
  if ($Variant -eq 'CopyStreamRecord') {
    $replacement = @'
      if ($shell.Streams.Error.Count) {
        $record = $shell.Streams.Error[0]
        $copy = [Management.Automation.ErrorRecord]::new(
          $record.Exception, $record.FullyQualifiedErrorId, $record.CategoryInfo.Category, $record.TargetObject)
        if ($record.ErrorDetails) { $copy.ErrorDetails = $record.ErrorDetails }
        $PSCmdlet.ThrowTerminatingError($copy)
      }
'@
    $text = $text.Replace($stream, $replacement.TrimEnd())
  }
  $text
}

function Get-ErrorShape($Record) {
  $inner = $Record.Exception.InnerException
  $innerRecord = if ($inner -is [Management.Automation.IContainsErrorRecord]) { $inner.ErrorRecord }
  [ordered]@{
    Id            = $Record.FullyQualifiedErrorId
    Category      = [string]$Record.CategoryInfo.Category
    Message       = $Record.Exception.Message
    Type          = $Record.Exception.GetType().FullName
    InnerType     = if ($inner) { $inner.GetType().FullName }
    InnerId       = if ($innerRecord) { $innerRecord.FullyQualifiedErrorId }
    InnerCategory = if ($innerRecord) { [string]$innerRecord.CategoryInfo.Category }
    Command       = $Record.InvocationInfo.MyCommand.Name
  }
}

function Get-MemoryIdentity {
  $null = [Dumplings.RetentionAudit.Probe]::Snapshot($true)
  [ordered]@{
    Markers   = [Dumplings.RetentionAudit.Probe]::LiveMarkers()
    Contexts  = [Dumplings.RetentionAudit.Probe]::LiveContexts()
    Runspaces = [Dumplings.RetentionAudit.Probe]::LiveRunspaces()
  }
}

$stage = (& (Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $out 'stage') -Plugin Installer.Install4j, Installer.Toolkit).FullName
$moduleRoot = Join-Path $stage 'Modules/Installer.Install4j'
$stagedInvoker = Join-Path $moduleRoot 'Invoke-IndependentInstallerCommand.ps1'
Set-Content -LiteralPath $stagedInvoker -Value (Add-BoundaryObservation ([IO.File]::ReadAllText($stagedInvoker)))
$null = & (Join-Path $stage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
$family = Import-InstallerFamilyPlugin -Path (Join-Path $moduleRoot 'Installer.Install4j.psd1')
$realRegistry = New-InstallerFamilyRegistry -Plugin $family
. $stagedInvoker

$script:syntheticLibrary = Join-Path $out 'audit'
$installers = (New-Item -Path (Join-Path $script:syntheticLibrary 'Installers') -ItemType Directory).FullName
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'AuditNative.psm1') -Destination $installers
$stubPath = Join-Path $out 'dummy.txt'
Set-Content -LiteralPath $stubPath -Value 'Synthetic input.'
$script:table = [Management.Automation.Runspaces.TypeTable]::LoadDefaultTypeFiles()
$synthetic = New-InstallerFamilyRegistry -Plugin @{
  Id         = 'audit'
  Probe      = {
    param($Path, $Options)
    if (![IO.Path]::IsPathFullyQualified($Path)) { throw 'Expected a resolved path.' }
    if ($Options.Reject) { @{ Applicability = 'mismatch' } } else { @{ Applicability = 'match'; Role = 'outer' } }
  }
  Operations = @{
    Inspect = {
      param($Path, $Options)
      Invoke-IndependentInstallerCommand -LibraryRoot $script:syntheticLibrary -ModuleName AuditNative -Command Get-AuditMarker -Path $Path -Options $Options -TypeTable $script:table
    }
  }
}
. (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
$path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'install4j_windows_3_2_5.exe')
$fixtureHash = (Get-FileHash -LiteralPath $path).Hash
if ($fixtureHash -cne '857D287A33DF10B541C8CC0B3881760EE086001C4095819976318B972C32C344') { throw 'Fixture SHA-256 mismatch.' }

Write-Error 'Existing caller history' -ErrorAction SilentlyContinue
$seed = $global:Error[0]
$mismatch = Invoke-InstallerFamilyOperation -Path $stubPath -Registry $synthetic -Options @{ Reject = $true }
$afterMismatch = [Dumplings.RetentionAudit.Probe]::InvokeCounts()

function Invoke-SyntheticCase($Options) {
  try {
    $reply = Invoke-InstallerFamilyOperation -Path $stubPath -Registry $synthetic -Options $Options
    [ordered]@{ Kind = $reply.DiagnosticKind; Diagnostic = $reply.DiagnosticMessage; Error = Get-ErrorShape $global:Error[0] }
  } catch {
    [ordered]@{ Kind = 'Thrown'; Diagnostic = $_.Exception.Message; Error = Get-ErrorShape $_ }
  }
}

$failure = foreach ($pass in 1..12) { Invoke-SyntheticCase @{ Fail = $true } }
$syntheticLive = Get-MemoryIdentity
$afterSynthetic = [Dumplings.RetentionAudit.Probe]::InvokeCounts()
$binding = Invoke-SyntheticCase @{ Fail = 'not a Boolean' }
$afterBinding = [Dumplings.RetentionAudit.Probe]::InvokeCounts()
$cancellation = Invoke-SyntheticCase @{ Cancel = $true }
$afterCancellation = [Dumplings.RetentionAudit.Probe]::InvokeCounts()
if ($mismatch.Applicability -ne 'mismatch' -or $failure.Kind -contains 'Thrown' -or
  $cancellation.Diagnostic -notlike '*Synthetic cancellation*') { throw 'Unexpected registry disposition.' }
$install4j = try {
  $null = Invoke-InstallerFamilyOperation -Path $path -Registry $realRegistry -Operation Expand -Options @{
    DestinationPath = Join-Path $out 'expanded'
    Name = 'README.txt'; MaximumExpandedBytes = 1; CollisionAction = 'Overwrite'
  }
  throw 'Limit unexpectedly accepted.'
} catch {
  if ($_.Exception.Message -notlike '*inline install4j content archive exceeds the 1-byte limit*') { throw }
  Get-ErrorShape $_
}

[ordered]@{
  Variant = $Variant; FixtureSha256 = $fixtureHash
  Mismatch = $mismatch.Applicability; MismatchDiagnostic = $mismatch.DiagnosticKind
  Synthetic = @($failure)[-1]; SyntheticLive = $syntheticLive
  Binding = $binding; Cancellation = $cancellation; Install4j = $install4j
  Calls         = @{
    AfterMismatch = $afterMismatch; AfterSynthetic = $afterSynthetic; AfterBinding = $afterBinding
    AfterCancellation = $afterCancellation
    AfterInstall4j    = [Dumplings.RetentionAudit.Probe]::InvokeCounts()
  }
  SeedPreserved = @($global:Error | Where-Object { [object]::ReferenceEquals($_, $seed) }).Count -eq 1
} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'boundary.json')
