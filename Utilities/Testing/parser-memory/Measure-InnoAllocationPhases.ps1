#Requires -Version 7.4
<#
.SYNOPSIS
  Attribute managed allocations to startup, native module import and inspection.
.PARAMETER RunDirectory
  A completed single-fixture Inno parser-memory run. Reads its frozen stage and
  verifies the input hash. Does not execute an installer or modify the stage.
.PARAMETER Passes
  Number of independent private runspaces. Discard the first for cold JIT costs.
.NOTES
  Run in a fresh pwsh process. Catalog replay measures the same work in
  isolation; its bytes are not additive to the production parse phases.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$RunDirectory,
  [ValidateRange(2, 32)][int]$Passes = 8
)

$ErrorActionPreference = 'Stop'
$run = Get-Content -LiteralPath (Join-Path $RunDirectory 'run.json') -Raw | ConvertFrom-Json
if ($run.Cases.Count -ne 1 -or $run.Cases[0].Family -ne 'Inno') { throw 'Expected exactly one staged Inno fixture.' }
$case = $run.Cases[0]
if ((Get-FileHash -LiteralPath $case.Path).Hash -cne $case.Sha256) { throw 'Fixture hash mismatch.' }
$root = (Get-Item -LiteralPath (Join-Path $RunDirectory 'stage/Modules/Installer.Inno.InProcess')).FullName
$native = Join-Path $root 'Libraries/Installers/Inno.psm1'
$table = [Management.Automation.Runspaces.TypeTable]::LoadDefaultTypeFiles()
$helpers = [string[]]@(foreach ($name in 'Runtime', 'Binary', 'FileSystem', 'Archive', 'PE', 'InstallerDiagnostics', 'InstallerEvidence') {
    Join-Path $root "Libraries/Infrastructure/$name.psm1"
  })

# Both controls run after inspection in the private session. Resolve rows from
# the original catalog rather than looking them up in the descriptor cache.
$replayRows = {
  & (Get-Module InnoFormat -All) {
    foreach ($format in $Script:InnoFormatCatalog.Formats) { $null = Resolve-InnoCatalogFormat -Format $format }
    $Script:InnoFormatCatalog.Formats.Count
  }
}
for ($pass = 1; $pass -le $Passes; $pass++) {
  $start = [GC]::GetTotalAllocatedBytes($true)
  $state = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
  $state.ThrowOnRunspaceOpenError = $true
  $state.Types.Clear()
  $state.Types.Add([Management.Automation.Runspaces.SessionStateTypeEntry]::new($table))
  $state.ImportPSModule($helpers)
  $session = [runspacefactory]::CreateRunspace($state)
  $shell = [powershell]::Create()
  try {
    $session.Open()
    $shell.Runspace = $session
    $opened = [GC]::GetTotalAllocatedBytes($true)
    $null = $shell.AddCommand('Import-Module').AddParameter('Name', $native).AddParameter('ErrorAction', 'Stop').Invoke()
    if ($shell.Streams.Error.Count) { throw $shell.Streams.Error[0] }
    $imported = [GC]::GetTotalAllocatedBytes($true)
    $shell.Commands.Clear()
    $null = $shell.AddCommand('Inno\Get-InnoInfo').AddParameter('Path', $case.Path).AddParameter('ErrorAction', 'Stop')
    if ($case.Architecture) { $null = $shell.AddParameter('Architecture', $case.Architecture) }
    $result = $shell.Invoke()
    if ($shell.Streams.Error.Count) { throw $shell.Streams.Error[0] }
    if ($result.Count -ne 1 -or $result[0].InstallerType -ne 'inno') { throw 'Expected one Inno inspection.' }
    $inspected = [GC]::GetTotalAllocatedBytes($true)
    $shell.Commands.Clear()
    $catalog = $shell.AddCommand('Import-PowerShellDataFile').AddParameter('LiteralPath', (Join-Path $root 'Libraries/Installers/InnoFormatCatalog.psd1')).AddParameter('SkipLimitCheck').Invoke()
    if ($shell.Streams.Error.Count) { throw $shell.Streams.Error[0] }
    $read = [GC]::GetTotalAllocatedBytes($true)
    $shell.Commands.Clear()
    $count = $shell.AddScript($replayRows.ToString()).Invoke()
    if ($shell.Streams.Error.Count) { throw $shell.Streams.Error[0] }
    if ($count.Count -ne 1 -or $count[0] -ne $catalog[0].Formats.Count) { throw 'Catalog replay did not resolve every row.' }
    $resolved = [GC]::GetTotalAllocatedBytes($true)
    [pscustomobject]@{
      Pass = $pass; CatalogRows = $count[0]; InfrastructureBytes = $opened - $start
      InnoImportBytes = $imported - $opened; InspectionBytes = $inspected - $imported
      ReplayCatalogReadBytes = $read - $inspected; ReplayResolveAllBytes = $resolved - $read
    }
  } finally {
    $result = $catalog = $null
    $shell.Dispose()
    $session.Dispose()
  }
}
