#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [Parameter(Mandatory)][string]$HostStage,
  [Parameter(Mandatory)][string]$PluginManifest,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$WorkDirectory,
  [switch]$MultiDisk
)

$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
[Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
$start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'), '-NoProfile -NonInteractive -Command "exit 0"')
$start.UseShellExecute = $false
$childCreationError = $null
try {
  $child = [Diagnostics.Process]::Start($start)
  $child.Dispose()
  throw 'The proof process was able to start a child.'
} catch [ComponentModel.Win32Exception] {
  $childCreationError = $_.Exception.NativeErrorCode
  if ($childCreationError -ne 1816) { throw }
}

$null = & (Join-Path $HostStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
$fileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
$runspaces = @(Get-Runspace).InstanceId
$family = Import-InstallerFamilyPlugin -Path $PluginManifest
$registry = New-InstallerFamilyRegistry -Plugin $family

Set-Location -LiteralPath $WorkDirectory
if ($PWD.ProviderPath -eq [Environment]::CurrentDirectory) {
  throw 'The proof requires distinct caller and process working directories.'
}

$result = @{
  ChildCreationError = $childCreationError
  Detect             = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Family 'Inno Setup' -Operation Detect
  Auto               = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Detect
  FormatInfo         = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation FormatInfo
  Inspect            = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Options @{ Architecture = 'x64' }
}

$options = @{ DestinationPath = './payloads'; MaximumExpandedBytes = 32MB }
if ($MultiDisk) {
  $options.Name = 'payload.bin'
  $options.DiskSourcePath = './media'
} else {
  $options.Name = 'WinSCP.exe'
  $result.Mismatch = Invoke-InstallerFamilyOperation (Join-Path $PSHOME 'pwsh.exe') -Registry $registry -Operation Detect
  $result.Script = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Script -Options @{
    IncludeDisassembly = $true; MaximumDisassemblyCharacters = 2048
  }

  try {
    $null = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options @{
      DestinationPath = './prompt'; Name = $options.Name; CollisionAction = 'Prompt'
    }
    throw 'The noninteractive Expand operation accepted Prompt.'
  } catch {
    $result.PromptFailure = $_.Exception.Message
  }
  $result.PromptCreatedDirectory = Test-Path -LiteralPath './prompt'
}

$expanded = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options $options
$result.Payloads = @($expanded.Result | ForEach-Object {
    @{
      Path   = [IO.Path]::GetRelativePath($WorkDirectory, $_.FullName)
      Length = $_.Length
      Sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    }
  })

if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $fileSystem -or
  (Get-Command Get-InnoFormatInfo, Get-InnoInfo, Get-InnoPascalScriptInfo, Expand-InnoInstaller -ErrorAction SilentlyContinue)) {
  throw 'The in-process parser changed the host command table.'
}
if (Compare-Object $runspaces @(Get-Runspace).InstanceId) {
  throw 'The in-process parser leaked a runspace.'
}

$result | ConvertTo-Json -Depth 100 -Compress
