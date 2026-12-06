#Requires -Version 7.4
[CmdletBinding()]
param ([Parameter(Mandatory)][string]$CasePath, [Parameter(Mandatory)][string]$AttemptDirectory)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'InstallerProfile.Common.ps1')
$Case = Get-Content -LiteralPath $CasePath -Raw | ConvertFrom-Json -AsHashtable
$PhasePath = Join-Path $AttemptDirectory 'phase.txt'

function Set-ProfilePhase([string]$Name) {
  $script:Phase = $Name
  [IO.File]::WriteAllText($PhasePath, $Name)
}

function Invoke-StaticProfileInspect {
  param ($Descriptor, $Registry, [string]$Path, [Collections.IDictionary]$Options)

  if ($Registry) {
    $Reply = Invoke-InstallerFamilyOperation -Registry $Registry -Family $Descriptor.Id -Path $Path -Options $Options
    if ($Reply.Applicability -cne 'match' -or $Reply.DiagnosticKind) {
      throw "Registry Inspect did not match: $($Reply.Applicability) $($Reply.DiagnosticKind) $($Reply.DiagnosticMessage)"
    }
    return , $Reply.Result
  } else {
    $Info = & $Descriptor.Operations.Inspect $Path $Options $null
    return , $Info
  }
}

function Invoke-StaticProfilePass {
  param ($Descriptor, $Registry, [string]$Path, [Collections.IDictionary]$Options, [Diagnostics.Process]$Process, [int]$Pass)

  $OtherBefore = Get-InstallerProfileCpu
  $Process.Refresh()
  $Cpu = $Process.TotalProcessorTime
  $From = [GC]::GetTotalAllocatedBytes($true)
  $Time = [Diagnostics.Stopwatch]::GetTimestamp()
  $Info = Invoke-StaticProfileInspect -Descriptor $Descriptor -Registry $Registry -Path $Path -Options $Options
  $Milliseconds = [Diagnostics.Stopwatch]::GetElapsedTime($Time).TotalMilliseconds
  $Allocated = [GC]::GetTotalAllocatedBytes($true) - $From
  $Process.Refresh()
  $ProcessCpu = ($Process.TotalProcessorTime - $Cpu).TotalMilliseconds
  $OtherAfter = Get-InstallerProfileCpu
  $OtherCpu = 0.0
  foreach ($Id in $OtherBefore.Keys) {
    if ($OtherAfter.ContainsKey($Id)) { $OtherCpu += [math]::Max(0, ($OtherAfter[$Id] - $OtherBefore[$Id]) * 1000) }
  }
  if ($null -eq $Info -or $Info -is [array]) { throw 'Inspect did not return exactly one metadata result.' }
  [pscustomobject]@{
    Pass = $Pass; Warmup = $Pass -eq 0; Milliseconds = $Milliseconds; CpuMilliseconds = $ProcessCpu
    AllocatedBytes = $Allocated; ObservedPeerShellCpuMilliseconds = $OtherCpu
    Identity = [ordered]@{
      ProductCode = [string]$Info.ProductCode; InstallerType = [string]$Info.InstallerType; DisplayVersion = [string]$Info.DisplayVersion
      Diagnostics = @($Info.Diagnostics | Where-Object { $_ } | ForEach-Object { [string]$_.Id })
    }
    Root     = [WeakReference]::new($Info)
  }
}

$Outcome = [ordered]@{ Family = $Case.Family; Status = 'Failed'; Phase = 'Discovery'; Samples = @() }
$Scratch = [IO.Directory]::CreateDirectory((Join-Path $AttemptDirectory 'temp')).FullName
$env:TEMP = $env:TMP = $Scratch
$env:DUMPLINGS_TEST_OFFLINE = '1'
$env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
Remove-Item Env:NO_PROXY -ErrorAction Ignore
Set-Location -LiteralPath $Scratch
[Environment]::CurrentDirectory = $Scratch
$Process = [Diagnostics.Process]::GetCurrentProcess()
try {
  Set-ProfilePhase 'Discovery'
  $Routes = @(Get-InstallerProfileRoutes $Case.Repository | Where-Object Family -EQ $Case.Family)
  $Outcome.Routes = $Routes
  $Available = @($Routes | Where-Object Kind -EQ 'NativeDescriptor' | Sort-Object @{e = { $_.Plugin -notlike '*.InProcess' } }, Plugin)
  if (!$Available.Count) {
    $Outcome.Status = if ($Routes.Kind -contains 'DiscoveryError' -or $Routes.Kind -contains 'UnstagedDescriptor') { 'RouteUnavailable' } else { 'NoInProcessRoute' }
    return
  }
  $Route = $Available[0]
  $Outcome.Route = $Route
  Set-ProfilePhase 'Fixture'
  $Fixture = [IO.Path]::GetFullPath((Join-Path $Case.FixtureRoot $Case.Pin.RelativePath))
  if (!$Fixture.StartsWith($Case.FixtureRoot.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Fixture path leaves the pinned fixture root: $Fixture"
  }
  if (!(Test-Path -LiteralPath $Fixture -PathType Leaf)) {
    $Outcome.Status = 'FixtureMissing'
    $Outcome.Detail = $Fixture
    return
  }
  $Hash = (Get-FileHash -LiteralPath $Fixture).Hash
  $Outcome.Fixture = [ordered]@{ Path = $Fixture; ExpectedSha256 = $Case.Pin.Sha256; Sha256 = $Hash; Bytes = (Get-Item -LiteralPath $Fixture).Length }
  if ($Hash -cne $Case.Pin.Sha256) {
    $Outcome.Status = 'FixtureHashMismatch'
    return
  }

  Set-ProfilePhase 'Stage'
  $StagePath = Join-Path $AttemptDirectory 'stage'
  $ManifestRelativePath = "Plugins/$($Route.Plugin)/$($Route.Plugin).psd1"
  $Manifest = if ($Case.StagePath) { Join-Path $Case.StagePath $ManifestRelativePath } else { Join-Path $Case.Repository $Route.ManifestSource }
  $Spec = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData.DumplingsInstallerPlugin
  $RequiredServices = @($Spec.Requires | Where-Object { $_ })
  $UnknownServices = @($RequiredServices | Where-Object { $_ -notin @('advanced-installer-msi', 'installer.msi') })
  if ($UnknownServices.Count) {
    $Outcome.Status = 'ServiceUnavailable'
    $Outcome.Detail = "No profiling provider is configured for: $($UnknownServices -join ', ')."
    return
  }
  $Plugins = @($Route.Plugin)
  if ($RequiredServices -ccontains 'advanced-installer-msi') { $Plugins += 'Installer.AdvancedInstaller' }
  if ($RequiredServices -ccontains 'installer.msi') { $Plugins += 'Installer.MSI' }
  $Start = [Diagnostics.Stopwatch]::GetTimestamp()
  if ($Case.StagePath) {
    # Copy the frozen export so the measured worker owns its private stage.
    Copy-Item -LiteralPath $Case.StagePath -Destination $StagePath -Recurse
  } else {
    $null = & (Join-Path $Case.Repository 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin $Plugins -Destination $StagePath
  }
  $Outcome.StageMilliseconds = [Diagnostics.Stopwatch]::GetElapsedTime($Start).TotalMilliseconds
  $Staged = Join-Path $StagePath $ManifestRelativePath
  Get-ChildItem -LiteralPath $StagePath -Recurse -File | Sort-Object FullName | ForEach-Object {
    [pscustomobject]@{
      Path   = [IO.Path]::GetRelativePath($StagePath, $_.FullName)
      Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash
    }
  } | Export-Csv -LiteralPath (Join-Path $AttemptDirectory 'stage-hashes.csv') -NoTypeInformation

  Set-ProfilePhase 'Import'
  # Load harness instrumentation outside the family import and parse counters.
  Add-Type -LiteralPath $Case.MemorySampler
  $ImportFrom = [GC]::GetTotalAllocatedBytes($true)
  $ImportStart = [Diagnostics.Stopwatch]::GetTimestamp()
  $Services = @{}
  if ($RequiredServices -ccontains 'advanced-installer-msi') {
    $null = & (Join-Path $StagePath 'Import-Plugins.ps1') -Plugin 'Installer.AdvancedInstaller'
    $Services = Get-AdvancedInstallerMsiService
  } elseif ($RequiredServices -ccontains 'installer.msi') {
    $null = & (Join-Path $StagePath 'Import-Plugins.ps1') -Plugin 'Installer.MSI'
    $Services['installer.msi'] = [pscustomobject]@{
      GetInfo          = Get-Command -Name Get-MsiInstallerInfo -ErrorAction Stop
      GetPartialInfo   = Get-Command -Name Get-MsiPartialInfo -ErrorAction Stop
      ResolveCondition = Get-Command -Name Resolve-MsiConditionExpression -ErrorAction Stop
    }
  }
  $Outcome.Services = @($Services.Keys)
  $StagedRegistry = Join-Path $StagePath 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
  Import-Module -Name ((Test-Path -LiteralPath $StagedRegistry -PathType Leaf) ? $StagedRegistry : $Case.RegistryModule) -ErrorAction Stop
  $Descriptor = Import-InstallerFamilyPlugin -Path $Staged -Service $Services
  $Outcome.ImportMilliseconds = [Diagnostics.Stopwatch]::GetElapsedTime($ImportStart).TotalMilliseconds
  $Outcome.ImportAllocatedBytes = [GC]::GetTotalAllocatedBytes($true) - $ImportFrom
  if ($Descriptor.Id -cne $Route.RegisteredId -or !$Descriptor.Operations.Contains('Inspect')) {
    throw "Staged descriptor '$($Descriptor.Id)' does not match the discovered Inspect route."
  }
  $Outcome.RegisteredId = $Descriptor.Id
  $Outcome.Aliases = @($Descriptor.Aliases)
  # Advanced Installer's Inspect returns metadata from the probe context.
  $Registry = if ($Descriptor.Id -ceq 'advanced-installer') { New-InstallerFamilyRegistry -Plugin @($Descriptor) }
  $Outcome.MeasurementRoute = $Registry ? 'RegistryProbeAndInspect' : 'DirectInspect'
  $Options = if ($Case.Pin.Options) { $Case.Pin.Options } else { @{} }
  $Outcome.Options = $Options
  $Samples = [Collections.Generic.List[object]]::new()
  $Outcome.Samples = $Samples
  for ($Pass = 0; $Pass -le $Case.WarmPasses; $Pass++) {
    Set-ProfilePhase "Inspect-$Pass"
    $Sample = Invoke-StaticProfilePass -Descriptor $Descriptor -Registry $Registry -Path $Fixture -Options $Options -Process $Process -Pass $Pass
    $LastRoot = $Sample.Root
    $Sample.PSObject.Properties.Remove('Root')
    $Samples.Add($Sample)
  }
  Set-ProfilePhase 'PostGc'
  $Outcome.AfterRelease = [Dumplings.Testing.ParserMemory.Sampler]::Snapshot($Process)
  [Dumplings.Testing.ParserMemory.Sampler]::Collect()
  $Outcome.PostGc = [Dumplings.Testing.ParserMemory.Sampler]::Snapshot($Process)
  $Outcome.LastResultRootAlive = $LastRoot.IsAlive
  $Outcome.ScratchFiles = @(Get-ChildItem -LiteralPath $Scratch -Recurse -File -Force).Count
  if ($Case.CaptureResult) {
    Set-ProfilePhase 'Capture'
    $Info = Invoke-StaticProfileInspect -Descriptor $Descriptor -Registry $Registry -Path $Fixture -Options $Options
    if ($null -eq $Info -or $Info -is [array]) { throw 'Capture did not return exactly one metadata result.' }
    Write-InstallerProfileJson $Info (Join-Path $AttemptDirectory 'metadata.json') -Depth 50
  }
  $Outcome.Status = 'Measured'
  Set-ProfilePhase 'Done'
} catch {
  $Outcome.Status = 'Failed'
  $Outcome.Detail = $_.Exception.Message
  $Outcome.ErrorId = $_.FullyQualifiedErrorId
  $Outcome.Stack = $_.ScriptStackTrace
} finally {
  $Outcome.Phase = $script:Phase
  $Process.Dispose()
  Write-InstallerProfileJson $Outcome (Join-Path $AttemptDirectory 'result.json')
}
