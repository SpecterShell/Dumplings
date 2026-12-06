#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('ImportOnly', 'ManagedInfrastructure')][string]$Mode,
  [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
$out = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
$runtime = Join-Path $repo 'Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Runtime.psm1'
$cacheField = (Get-Command Add-Type).ImplementingType.GetField('s_sourceAssemblyCache', 'NonPublic,Static')
if (-not $cacheField) { throw 'This PowerShell version has a different Add-Type cache layout.' }
$table = [Management.Automation.Runspaces.TypeTable]::LoadDefaultTypeFiles()
$typeName = 'Dumplings.InstallerInfrastructure.BinaryIO'

function Invoke-AuditRunspace {
  $state = [initialsessionstate]::CreateDefault2()
  $state.Types.Clear()
  $state.Types.Add([Management.Automation.Runspaces.SessionStateTypeEntry]::new($table))
  $state.ImportPSModule([string[]]@($runtime))
  $session = [runspacefactory]::CreateRunspace($state)
  try {
    $session.Open()
    $shell = [powershell]::Create()
    try {
      $shell.Runspace = $session
      if ($Mode -eq 'ManagedInfrastructure') { $null = $shell.AddCommand('Runtime\Import-InstallerInfrastructure') }
      else { $null = $shell.AddScript('$null') }
      $null = $shell.Invoke()
      if ($shell.Streams.Error.Count) { throw $shell.Streams.Error[0] }
    } finally { $shell.Dispose() }
  } finally { $session.Dispose() }
}

function Get-AssemblyCheckpoint([int]$Pass) {
  [GC]::Collect([GC]::MaxGeneration, [GCCollectionMode]::Forced, $true, $true)
  [GC]::WaitForPendingFinalizers()
  [GC]::Collect([GC]::MaxGeneration, [GCCollectionMode]::Forced, $true, $true)
  $default = [Runtime.Loader.AssemblyLoadContext]::Default
  $cache = $cacheField.GetValue($null)
  $assemblies = @($default.Assemblies | Where-Object { $_.GetType($typeName, $false) })
  [ordered]@{
    Pass                            = $Pass
    ManagedBytes                    = [GC]::GetTotalMemory($false)
    GcCommittedBytes                = [GC]::GetGCMemoryInfo().TotalCommittedBytes
    ManagedInfrastructureAssemblies = $assemblies.Count
    ModuleIds                       = @($assemblies | ForEach-Object { $_.ManifestModule.ModuleVersionId })
    DefaultIsCollectible            = $default.IsCollectible
    InSourceCache                   = @($assemblies | Where-Object { $cache.Values.Contains($_) }).Count
  }
}

$samples = @(
  Get-AssemblyCheckpoint 0
  foreach ($pass in 1..32) {
    Invoke-AuditRunspace
    if ($pass -in 1, 8, 32) { Get-AssemblyCheckpoint $pass }
  }
)
[ordered]@{
  Mode = $Mode; PowerShell = $PSVersionTable.PSVersion.ToString()
  Framework     = [Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
  RuntimeSha256 = (Get-FileHash -LiteralPath $runtime).Hash
  Samples       = $samples
} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'measure.json')
