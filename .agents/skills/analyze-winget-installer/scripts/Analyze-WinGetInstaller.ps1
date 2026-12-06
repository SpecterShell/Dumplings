#Requires -Version 7.4
<#
.SYNOPSIS
  Run the WinGet installer analyzer using the composition's root Preset.yaml.
.DESCRIPTION
  Use a fresh PowerShell session. Load the selected plugins and runtime instances, then serialize the static inspection as JSON.
  The script does not run lifecycle hooks, start a task worker, or execute the installer.
.PARAMETER Path
  The installer path to inspect.
.PARAMETER RepoRoot
  The Dumplings repository root. If omitted, the script walks upward from this file.
.PARAMETER DetectorTimeoutSeconds
  Deprecated. The analyzer runs detectors in-process.
.PARAMETER ScanBytes
  Total byte budget used for bounded multi-window string heuristics.
.PARAMETER ExtractEmbeddedMsi
  For Advanced Installer, also try static extraction of embedded MSI metadata.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory, Position = 0)]
  [string]$Path,

  [string]$RepoRoot,

  [ValidateRange(1, 300)]
  [int]$DetectorTimeoutSeconds = 30,

  [ValidateRange(4096, 268435456)]
  [int64]$ScanBytes = 16777216,

  [switch]$ExtractEmbeddedMsi
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$StorePreset = 'Preset.yaml'

function Resolve-DumplingsRoot {
  param([string]$StartPath, [string]$Preset)

  $Current = Get-Item -LiteralPath $StartPath -Force
  if (-not $Current.PSIsContainer) { $Current = $Current.Directory }

  while ($Current) {
    if ((Test-Path -LiteralPath (Join-Path $Current.FullName 'Core/Libraries/PluginStore.psm1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Current.FullName $Preset) -PathType Leaf)) {
      return $Current.FullName
    }
    $Current = $Current.Parent
  }

  throw 'Unable to locate the Dumplings repository root.'
}

if (-not $RepoRoot) {
  $RepoRoot = Resolve-DumplingsRoot -StartPath $PSScriptRoot -Preset $StorePreset
}

if ($PSBoundParameters.ContainsKey('DetectorTimeoutSeconds')) {
  Write-Warning 'DetectorTimeoutSeconds is deprecated for the analyzer wrapper; detectors run in-process.'
}

$Yaml = (Import-PowerShellDataFile -LiteralPath (Join-Path $RepoRoot 'PowerShellModules.psd1')).Modules | Where-Object Name -CEQ 'powershell-yaml'
Import-Module -Name $Yaml.Name -RequiredVersion $Yaml.Version -ErrorAction Stop
$CoreLibraries = Join-Path $RepoRoot 'Core/Libraries'
Import-Module -Name (Join-Path $CoreLibraries 'PluginStore.psm1') -Scope Local -ErrorAction Stop
$Plan = PluginStore\Get-DumplingsPluginLoadPlan -Path (Join-Path $RepoRoot $StorePreset)
if ($Plan.Entries.Id -cnotcontains 'WinGet.Analysis') {
  throw "Installer analysis requires the 'WinGet.Analysis' plugin to be selected in '$($Plan.PresetPath)'."
}

$Loaded = $null
try {
  $Loaded = . Import-DumplingsPluginLoadPlan -Plan $Plan -PassThru
  if ($Loaded.Families.Count) { $null = New-InstallerFamilyRegistry -Plugin $Loaded.Families -ErrorAction Stop }
  $Analyze = Get-Command -Name Get-WinGetInstallerAnalysis -CommandType Function -ListImported -ErrorAction SilentlyContinue
  if (!$Analyze) { throw "The selected 'WinGet.Analysis' plugin did not export Get-WinGetInstallerAnalysis." }
  & $Analyze -Path $Path -ScanBytes $ScanBytes -ExtractEmbeddedMsi:$ExtractEmbeddedMsi.IsPresent | ConvertTo-Json -Depth 30
} finally {
  if ($Loaded -and $Loaded.InstallerPresetEnabled) {
    Disable-InstallerParserPreset
  } elseif ($Loaded -and $Loaded.Runtime) {
    $Loaded.Runtime.Dispose()
  }
}
