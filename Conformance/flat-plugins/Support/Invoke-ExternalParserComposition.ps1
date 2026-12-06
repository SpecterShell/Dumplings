#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][ValidateSet('Detect', 'Inspect')][string]$Operation
)

$ErrorActionPreference = 'Stop'
$ErrorView = 'NormalView'
$env:PSModulePath = Join-Path $PSHOME 'Modules'
Set-Location -LiteralPath $PSScriptRoot
[Environment]::CurrentDirectory = $PSScriptRoot

Add-Type -Path (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
[Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
$start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'), '-NoProfile -NonInteractive -Command "exit 0"')
$start.UseShellExecute = $false
$childCreationError = $null
try {
  $child = [Diagnostics.Process]::Start($start)
  $child.Dispose()
} catch [ComponentModel.Win32Exception] {
  $childCreationError = $_.Exception.NativeErrorCode
}
if ($childCreationError -ne 1816) { throw "Expected a process quota denial; got Win32 error '$childCreationError'." }

$null = & (Join-Path $Stage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
$callerPaths = @{}
foreach ($command in 'Resolve-InstallerFileSystemPath', 'Import-InstallerFamilyPlugin', 'New-InstallerFamilyRegistry', 'Invoke-InstallerFamilyOperation') {
  $callerPaths[$command] = (Get-Command $command).Module.Path
}
function Get-NSISInfo { 'caller-owned NSIS command' }
$runspaces = @(Get-Runspace).InstanceId

# The required service is for Selected-Msi, not detection or NSIS inspection.
$services = @{ 'advanced-installer-msi' = { throw 'Composition unexpectedly called the MSI service.' } }
Import-Module (Join-Path $Stage 'PluginLayout.psm1') -ErrorAction Stop
$layout = Read-DumplingsPluginStore -Path $Stage
$families = @(foreach ($plugin in $layout.Order | Where-Object { $_ -like '*.InProcess' }) {
    Import-InstallerFamilyPlugin -Path (Join-Path $Stage "Plugins/$plugin/$plugin.psd1") -Service $services
  })
$registry = New-InstallerFamilyRegistry -Plugin $families
$route = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $registry -Operation $Operation

foreach ($command in $callerPaths.Keys) {
  if ((Get-Command $command).Module.Path -cne $callerPaths[$command]) { throw "The plugin changed caller command '$command'." }
}
if ((Get-NSISInfo) -cne 'caller-owned NSIS command') { throw 'The plugin changed the caller-owned NSIS command.' }
$privateCommands = 'Get-AdvancedInstallerInfo', 'Get-InnoInfo', 'Get-NSISProbe', 'Get-SetupFactoryInfo', 'Get-QtInstallerFrameworkInfo', 'Invoke-InstallerBridgeCommand'
$leaked = @(Get-Command $privateCommands -ErrorAction SilentlyContinue)
if ($leaked.Count) { throw "Parser commands leaked into the caller: $($leaked.Name -join ', ')." }
if (Compare-Object $runspaces @(Get-Runspace).InstanceId) { throw 'A plugin leaked a parser runspace.' }

$stagePrefix = $Stage + [IO.Path]::DirectorySeparatorChar
$pwshPrefix = $PSHOME + [IO.Path]::DirectorySeparatorChar
$unexpected = Get-Module -All | Where-Object {
  $_.Path -and -not $_.Path.StartsWith($stagePrefix, [StringComparison]::OrdinalIgnoreCase) -and
  -not $_.Path.StartsWith($pwshPrefix, [StringComparison]::OrdinalIgnoreCase)
}
if ($unexpected) { throw "Loaded modules from outside the stage and PowerShell installation: $($unexpected.Path -join ', ')." }

@{
  ChildCreationError = $childCreationError
  Families           = @($families.Id | Sort-Object)
  Route              = $route
} | ConvertTo-Json -Compress -Depth 100
