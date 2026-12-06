#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('ErrorHistory', 'PrunedHistory', 'Success', 'Pool', 'Unpooled', 'Install4jLimit', 'Install4jSuccess')][string]$Mode,
  [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
$out = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
$plugins = Join-Path $repo 'Modules/Dumplings.Plugins/Plugins'
$toolkit = Join-Path $plugins 'Installer.Toolkit'
$binary = Join-Path $toolkit 'Source/Managed/InstallerInfrastructure/BinaryIO.cs'
$invoker = Join-Path $plugins 'Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1'
$registrySource = Join-Path $toolkit 'Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
$infra = Split-Path -Parent $binary
$probes = Join-Path $PSScriptRoot 'Probe.cs'
$sources = @($binary, (Join-Path $infra 'PatternSearch.cs'), (Join-Path $infra 'PEImageReader.cs'), $probes)
Add-Type -Path $sources
$nativeProof = $null

function Get-HistoryRoot {
  $seen = [Collections.Generic.HashSet[object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
  $nativeCommandReferences = 0
  foreach ($errorRecord in $global:Error) {
    # Inspect both the entry and the ErrorRecord on a wrapped RuntimeException.
    for ($record = $errorRecord; $record; ) {
      if ($record.TargetObject -is [Dumplings.RetentionAudit.Probe+Marker] -and $seen.Add($record.TargetObject)) {
        if ([Dumplings.RetentionAudit.Probe]::CommandReferencesObservedContext($record.InvocationInfo.MyCommand)) {
          $nativeCommandReferences++
        }
      }
      $inner = $record.Exception.InnerException
      if ($inner -isnot [Management.Automation.IContainsErrorRecord] -or [object]::ReferenceEquals($record, $inner.ErrorRecord)) { break }
      $record = $inner.ErrorRecord
    }
  }
  @{ Markers = $seen.Count; NativeCommandReferences = $nativeCommandReferences }
}

function Get-HistoryCheckpoint([string]$Phase) {
  $natural = [Dumplings.RetentionAudit.Probe]::Snapshot($false)
  $collected = [Dumplings.RetentionAudit.Probe]::Snapshot($true)
  $history = Get-HistoryRoot
  [ordered]@{
    Phase = $Phase; Natural = $natural; FullGc = $collected
    HistoryCount = $global:Error.Count; HistoryMarkers = $history.Markers
    HistoryNativeContextLinks = $history.NativeCommandReferences
    LiveMarkers               = [Dumplings.RetentionAudit.Probe]::LiveMarkers()
    LiveNativeContexts        = [Dumplings.RetentionAudit.Probe]::LiveContexts()
    LiveNativeRunspaces       = [Dumplings.RetentionAudit.Probe]::LiveRunspaces()
  }
}

if ($Mode -in 'Pool', 'Unpooled') {
  $samples = [Dumplings.RetentionAudit.Probe]::MeasurePool(($Mode -eq 'Pool'), 4, 64)
} elseif ($Mode -like 'Install4j*') {
  . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
  $path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'install4j_windows_3_2_5.exe')
  $hash = (Get-FileHash -LiteralPath $path).Hash
  if ($hash -cne '857D287A33DF10B541C8CC0B3881760EE086001C4095819976318B972C32C344') { throw 'Fixture SHA-256 mismatch.' }
  $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
  $stage = (& $build -Destination (Join-Path $out 'stage') -Plugin Installer.Install4j, Installer.Toolkit).FullName
  $root = Join-Path $stage 'Modules/Installer.Install4j'
  $helper = Join-Path $root 'Invoke-IndependentInstallerCommand.ps1'
  $original = [IO.File]::ReadAllText($helper)
  $afterOpen = '(?m)^    \$session\.Open\(\)(?=\r?$)'
  if ([regex]::Matches($original, $afterOpen).Count -ne 1) { throw 'Independent invoker open point changed.' }
  $observe = '    [Dumplings.RetentionAudit.Probe]::ObserveRunspace($session.SessionStateProxy.GetVariable(''ExecutionContext''), $session)'
  $instrumented = [regex]::Replace($original, $afterOpen, { param($match) $match.Value + "`r`n" + $observe })
  [IO.File]::WriteAllText($helper, $instrumented)
  $null = & (Join-Path $stage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
  $manifest = Join-Path $root 'Installer.Install4j.psd1'
  $registry = New-InstallerFamilyRegistry -Plugin (Import-InstallerFamilyPlugin -Path $manifest)
  $nativeProof = @{ FixtureSha256 = $hash; ManifestSha256 = (Get-FileHash -LiteralPath $manifest).Hash; ObservedInvokerSha256 = (Get-FileHash -LiteralPath $helper).Hash }
  $fail = $Mode -eq 'Install4jLimit'
  $options = @{
    DestinationPath = Join-Path $out 'expanded'
    Name = 'README.txt'; CollisionAction = 'Overwrite'; MaximumExpandedBytes = 512MB
  }
  $null = Invoke-InstallerFamilyOperation -Path $path -Registry $registry -Operation Expand -Options $options
  $global:Error.Clear()
  if ($fail) { $options.MaximumExpandedBytes = 1 }
  $samples = @(
    Get-HistoryCheckpoint 'warm'
    foreach ($pass in 1..8) {
      $failedAsExpected = $false
      try { $null = Invoke-InstallerFamilyOperation -Path $path -Registry $registry -Operation Expand -Options $options }
      catch {
        if (-not $fail -or $_.Exception.Message -notlike '*inline install4j content archive exceeds the 1-byte limit*') { throw }
        $failedAsExpected = $true
      }
      if ($failedAsExpected -ne $fail) { throw 'Unexpected Install4j expansion outcome.' }
    }
    Get-HistoryCheckpoint 'pass-8'
    $global:Error.Clear()
    Get-HistoryCheckpoint 'after-clear'
  )
} else {
  Import-Module (Join-Path $toolkit 'Libraries/Infrastructure/FileSystem.psm1')
  Import-Module $registrySource
  . $invoker
  $script:auditLibrary = Join-Path $out 'Libraries'
  $installers = (New-Item -Path (Join-Path $script:auditLibrary 'Installers') -ItemType Directory).FullName
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'AuditNative.psm1') -Destination $installers
  $script:auditTypeTable = [Management.Automation.Runspaces.TypeTable]::LoadDefaultTypeFiles()
  $fixture = Join-Path $out 'dummy.txt'
  Set-Content -LiteralPath $fixture -Value 'Synthetic input; never executed.'
  $registry = New-InstallerFamilyRegistry -Plugin @{
    Id = 'retention-audit'; Probe = { @{ Applicability = 'match'; Role = 'outer' } }
    Operations = @{
      Inspect = {
        param($Path, $Options)
        Invoke-IndependentInstallerCommand -LibraryRoot $script:auditLibrary -ModuleName AuditNative -Command Get-AuditMarker -Path $Path -Options $Options -TypeTable $script:auditTypeTable
      }
    }
  }
  $null = Invoke-InstallerFamilyOperation -Path $fixture -Registry $registry -Options @{ Fail = $false }
  $global:Error.Clear()
  $fail = $Mode -ne 'Success'
  $samples = @(
    Get-HistoryCheckpoint 'warm'
    foreach ($pass in 1..280) {
      $reply = Invoke-InstallerFamilyOperation -Path $fixture -Registry $registry -Options @{ Fail = $fail }
      if (($fail -and ($reply.DiagnosticKind -ne 'Incomplete' -or $reply.DiagnosticMessage -notlike '*Synthetic decoder failure*')) -or
        (-not $fail -and $reply.Result -ne 1)) { throw "Unexpected registry result: $($reply | ConvertTo-Json -Compress)" }
      $reply = $null
      if ($Mode -eq 'PrunedHistory') { $global:Error.Clear() }
      if ($pass -in 16, 64, 280) { Get-HistoryCheckpoint "pass-$pass" }
    }
    $global:Error.Clear()
    Get-HistoryCheckpoint 'after-clear'
  )
}

[ordered]@{
  Mode = $Mode; PowerShell = $PSVersionTable.PSVersion.ToString()
  Framework    = [Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
  ServerGc     = [Runtime.GCSettings]::IsServerGC
  NativeProof  = $nativeProof
  SourceHashes = @(Get-FileHash -LiteralPath ($sources + $invoker + $registrySource + $PSCommandPath + (Join-Path $PSScriptRoot 'AuditNative.psm1')) | Select-Object Path, Hash)
  Samples      = @($samples)
} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $out 'measure.json')
