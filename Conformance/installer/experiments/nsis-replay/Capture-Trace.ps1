#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param (
  [ValidateSet('dbeaver', 'tencent-fresh', 'bongocat', 'alist')][string[]]$Case = @('dbeaver', 'tencent-fresh', 'bongocat', 'alist'),
  [ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9-]*\z')][string]$RunName = ('capture-' + [guid]::NewGuid().ToString('N'))
)

$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
. (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
$Fixtures = @{
  dbeaver         = @{ File = 'dbeaver-ce-26.1.3-windows-x86_64.exe'; Options = @{ Architecture = 'x64' } }
  'tencent-fresh' = @{ File = 'TencentMeeting_0300000000_3.44.10.457_x86_64.publish.exe'; Options = @{ Architecture = 'x64'; FileSystem = @{}; FileSystemComplete = $true } }
  bongocat        = @{ File = 'BongoCat_1.1.0_x64-setup.exe'; Options = @{ Architecture = 'x64' } }
  alist           = @{ File = 'alist-desktop_3.60.0_x64-setup.exe'; Options = @{ Architecture = 'x64' } }
}

$TraceRoot = [IO.Directory]::CreateDirectory((Join-Path $Repo 'Sandbox/Evidence/nsis-native-experiments/traces')).FullName
$Output = Join-Path $TraceRoot $RunName
if (Test-Path -LiteralPath $Output) { throw "Choose a fresh trace run name: $Output" }
$null = [IO.Directory]::CreateDirectory($Output)
$Stage = (& (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin Installer.NSIS.InProcess -Destination (Join-Path $Output '_stage')).FullName
$Plugin = Join-Path $Stage 'Plugins/Installer.NSIS.InProcess'
$Simulator = Join-Path $Plugin 'Libraries/Installers/NSISSimulation.psm1'
$NativeSourceHash = (Get-FileHash -LiteralPath $Simulator).Hash
$Worker = Join-Path $PSScriptRoot 'Capture-Worker.ps1'
$Pwsh = Join-Path $PSHOME 'pwsh'

foreach ($Id in $Case) {
  $Fixture = $Fixtures[$Id]
  $FixturePath = Resolve-DumplingsTestFixturePath -RelativePath (Resolve-DumplingsTestFixtureCatalogPath $Fixture.File)
  $FixtureHash = Get-DumplingsTestFixtureHash -Path $FixturePath
  $Expected = (Get-Content -LiteralPath "$FixturePath.fixture.json" -Raw | ConvertFrom-Json).Sha256
  if ($FixtureHash -cne $Expected) { throw "Cached fixture hash mismatch for $Id." }
  $Directory = [IO.Directory]::CreateDirectory((Join-Path $Output $Id)).FullName
  [ordered]@{ Case = $Id; Path = $FixturePath; FixtureSha256 = $FixtureHash; SimulatorSha256 = $NativeSourceHash; Options = $Fixture.Options } |
    ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Directory 'input.json')
  & $Pwsh -NoProfile -NonInteractive -File $Worker -Stage $Stage -CaseDirectory $Directory
  if ($LASTEXITCODE) { throw "Native baseline failed for $Id." }
}

function Add-TraceHook ([string]$Before, [string]$After) {
  $Before = $Before.Replace("`r`n", "`n")
  $After = $After.Replace("`r`n", "`n")
  $Index = $Script:Text.IndexOf($Before, [StringComparison]::Ordinal)
  if ($Index -lt 0 -or $Script:Text.IndexOf($Before, $Index + $Before.Length, [StringComparison]::Ordinal) -ge 0) {
    throw "Expected exactly one instrumentation anchor: $Before"
  }
  $Script:Text = $Script:Text.Remove($Index, $Before.Length).Insert($Index, $After)
}

$Script:Text = [IO.File]::ReadAllText($Simulator).Replace("`r`n", "`n")
Add-TraceHook @'
  return [pscustomobject]@{
    State        = $State
    Layout       = $Layout
'@ @'
  $Script:NSISReplayCapture.Root($State.Registry)
  return [pscustomobject]@{
    State        = $State
    Layout       = $Layout
'@
Add-TraceHook '  $State.Registry[$Root][$Key][$Name] = $Value' @'
  $State.Registry[$Root][$Key][$Name] = $Value
  $Script:NSISReplayCapture.Write($State.Registry, $Root, $Key, $Name, $Value)
'@
Add-TraceHook '  if (-not ($State.Registry.ContainsKey($Root) -and $State.Registry[$Root].ContainsKey($Key))) { return }' @'
  if (-not ($State.Registry.ContainsKey($Root) -and $State.Registry[$Root].ContainsKey($Key))) { return }
  $Script:NSISReplayCapture.Delete($State.Registry, $Root, $Key, $Name)
'@
Add-TraceHook '  $State.Registry.Clear()' @'
  $Script:NSISReplayCapture.Clear($State.Registry)
  $State.Registry.Clear()
'@
Add-TraceHook '      $Result = Invoke-NSISEntry -State $PathState -Entry $PathState.Entries[$PathPosition]' @'
      $CaptureEntry = $PathState.Entries[$PathPosition]
      $Script:NSISReplayCapture.Enter($PathPosition, $CaptureEntry.Opcode, $CaptureEntry.RawOpcode)
      try { $Result = Invoke-NSISEntry -State $PathState -Entry $CaptureEntry }
      finally { $Script:NSISReplayCapture.Leave() }
'@
Add-TraceHook '            $BranchState = Copy-NSISExecutionState -State $PathState' @'
            $BranchState = Copy-NSISExecutionState -State $PathState
            $Script:NSISReplayCapture.Fork($BranchState.Registry, $PathState.Registry, $PathPosition, $CaptureEntry.Opcode, $CaptureEntry.RawOpcode)
'@
Add-TraceHook '    Merge-NSISExecutionStates -Target $State -State ([pscustomobject[]]@($TerminalPaths.State)) -InitialConditionalReasons $InitialConditionalReasons' @'
    $CaptureOldRegistry = $State.Registry
    $CaptureInputs = [Collections.IDictionary[]]@($TerminalPaths.State.Registry)
    Merge-NSISExecutionStates -Target $State -State ([pscustomobject[]]@($TerminalPaths.State)) -InitialConditionalReasons $InitialConditionalReasons
    $Script:NSISReplayCapture.Merge($CaptureOldRegistry, $State.Registry, $CaptureInputs, $SegmentStart)
'@
$Prelude = @'
Add-Type -LiteralPath (Join-Path $PSScriptRoot 'CaptureRuntime.cs') -ErrorAction Stop
$Script:NSISReplayCapture = [Dumplings.Conformance.NSIS.CaptureRuntime]::new($env:DUMPLINGS_NSIS_CAPTURE_DIRECTORY)

'@
$null = [IO.File]::Copy((Join-Path $PSScriptRoot 'CaptureRuntime.cs'), (Join-Path (Split-Path -Parent $Simulator) 'CaptureRuntime.cs'))
[IO.File]::WriteAllText($Simulator, $Prelude + $Script:Text)
$Tokens = $null; $ParseErrors = $null
$null = [Management.Automation.Language.Parser]::ParseFile($Simulator, [ref]$Tokens, [ref]$ParseErrors)
if ($ParseErrors.Count) { throw "Instrumented simulator did not parse: $ParseErrors" }

# The standalone adapter creates a private runspace. Flush and close the writer
# inside the staged facade before that runspace is disposed.
$Facade = Join-Path $Plugin 'Libraries/Installers/NSIS.psm1'
$Script:Text = [IO.File]::ReadAllText($Facade)
Add-TraceHook '$null = Import-Module (Join-Path $PSScriptRoot ''NSISSimulation.psm1'') -Force' @'
$Script:CaptureSimulator = Import-Module (Join-Path $PSScriptRoot 'NSISSimulation.psm1') -Force -PassThru
'@
Add-TraceHook '    $Simulation = Invoke-NSISStaticSimulation @SimulationArguments' @'
    try {
      $Simulation = Invoke-NSISStaticSimulation @SimulationArguments
      & $Script:CaptureSimulator { param($Registry) $Script:NSISReplayCapture.Complete($Registry) } $Simulation.State.Registry
    } finally {
      & $Script:CaptureSimulator { $Script:NSISReplayCapture.Dispose() }
    }
'@
[IO.File]::WriteAllText($Facade, $Script:Text)
$null = [Management.Automation.Language.Parser]::ParseFile($Facade, [ref]$Tokens, [ref]$ParseErrors)
if ($ParseErrors.Count) { throw "Instrumented facade did not parse: $ParseErrors" }

foreach ($Id in $Case) {
  $Directory = Join-Path $Output $Id
  & $Pwsh -NoProfile -NonInteractive -File $Worker -Stage $Stage -CaseDirectory $Directory -Instrumented
  if ($LASTEXITCODE) { throw "Instrumented simulation failed for $Id. Partial capture: $Directory" }
  & (Join-Path $PSScriptRoot 'Capture-Verify.ps1') -CaseDirectory $Directory
}

$StagePrefix = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Output)) + [IO.Path]::DirectorySeparatorChar
if (![IO.Path]::GetFullPath($Stage).StartsWith($StagePrefix, [StringComparison]::OrdinalIgnoreCase)) {
  throw "Unexpected transient stage path: $Stage"
}
Remove-Item -Recurse -Force -LiteralPath $Stage
Write-Output $Output
