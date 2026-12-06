#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [string]$Stage,
  [string]$Fixture,
  [string]$WorkDirectory,
  [string]$SidecarPath,
  [Parameter(Mandatory)][string]$ExternalManifest
)

$ErrorActionPreference = 'Stop'
$initialize = Join-Path $Stage 'Import-Plugins.ps1'
$childCreationError = $null

Add-Type -Path (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
[Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
$start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'), '-NoProfile -NonInteractive -Command "exit 0"')
$start.UseShellExecute = $false
$child = $null
try {
  $child = [Diagnostics.Process]::Start($start)
} catch [ComponentModel.Win32Exception] {
  $childCreationError = $_.Exception.NativeErrorCode
}
if ($child) {
  $child.WaitForExit()
  $child.Dispose()
  throw 'The proof process was able to start a child.'
}
if ($childCreationError -ne 1816) { throw "Expected a process quota denial; got Win32 error $childCreationError." }

$null = & $initialize -Plugin Installer.Toolkit
$fileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
$runspaces = @(Get-Runspace).InstanceId
$family = Import-InstallerFamilyPlugin -Path $ExternalManifest

$registry = New-InstallerFamilyRegistry -Plugin $family
$result = @{ ChildCreationError = $childCreationError }

function Get-ExpandFailure ([hashtable]$Options) {
  try {
    $null = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options $Options
  } catch {
    return $_.Exception.Message
  }
  throw 'The Expand operation unexpectedly succeeded.'
}

Push-Location -LiteralPath $WorkDirectory
try {
  if ($PWD.ProviderPath -eq [Environment]::CurrentDirectory) {
    throw 'The proof requires distinct caller and process working directories.'
  }

  if ($SidecarPath) {
    $expanded = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options @{
      DestinationPath = './sidecar output'; Name = 'payload.txt'; ExternalDataPath = $SidecarPath; MaximumExpandedBytes = 1MB
    }
    $result.Sidecar = @($expanded.Result | ForEach-Object {
        @{
          Path    = $_.FullName
          Content = (Get-Content -LiteralPath $_.FullName -Raw).TrimEnd()
        }
      })
  } else {
    $result.Evidence = @{
      Detect   = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Family nullsoft -Operation Detect
      Auto     = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Detect
      Inspect  = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Options @{ Architecture = 'x64'; Scope = 'user'; FileSystemComplete = $true }
      Switches = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Switches
    }

    $collision = New-Item -Path './payloads' -ItemType Directory
    $existing = New-Item -Path (Join-Path $collision.FullName 'bongo-cat.exe') -ItemType File -Value 'existing output'
    $options = @{ DestinationPath = './payloads'; Name = 'bongo-cat.exe'; MaximumExpandedBytes = 32MB }
    $expanded = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options $options
    $result.Expansion = @{
      Original = Get-Content -LiteralPath $existing.FullName -Raw
      Payloads = @($expanded.Result | ForEach-Object {
          @{
            Path   = [IO.Path]::GetRelativePath($WorkDirectory, $_.FullName)
            Length = $_.Length
            Sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
          }
        })
    }

    if ($ExternalManifest) {
      $skipped = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options ($options + @{ CollisionAction = 'Skip' })
      $result.SkippedCount = @($skipped.Result | Where-Object { $null -ne $_ }).Count
      $result.PromptFailure = Get-ExpandFailure -Options @{ DestinationPath = './prompt'; Name = 'bongo-cat.exe'; CollisionAction = 'Prompt' }
      $result.LimitFailure = Get-ExpandFailure -Options @{ DestinationPath = './bounded'; Name = 'bongo-cat.exe'; MaximumExpandedBytes = 1KB }
      $result.PromptCreatedDirectory = Test-Path -LiteralPath './prompt'
      $result.BoundedOutputExists = Test-Path -LiteralPath './bounded/bongo-cat.exe'
    }
  }
} finally {
  Pop-Location
}

if ($ExternalManifest) {
  if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $fileSystem -or
    (Get-Command Get-NSISProbe, Get-NSISInfo, Expand-NSISInstaller -ErrorAction SilentlyContinue)) {
    throw 'The in-process parser changed the host command table.'
  }
  if (Compare-Object $runspaces @(Get-Runspace).InstanceId) {
    throw 'The in-process parser leaked a runspace.'
  }
}

$result | ConvertTo-Json -Compress -Depth 100
