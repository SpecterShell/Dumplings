#Requires -Version 7.4
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$CasePath,
  [Parameter(Mandatory)][string]$AttemptDirectory
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Case = Get-Content -LiteralPath $CasePath -Raw | ConvertFrom-Json -AsHashtable
. (Join-Path $Case.Repository 'Utilities/Testing/performance/InstallerProfile.Common.ps1')

function Get-DirectoryFileManifest {
  param ([Parameter(Mandatory)][string]$RootPath)

  if (!(Test-Path -LiteralPath $RootPath -PathType Container)) { return @() }
  $Files = @(Get-ChildItem -LiteralPath $RootPath -Recurse -File -Force | Sort-Object FullName)
  $Items = [Collections.Generic.List[object]]::new($Files.Count)
  foreach ($File in $Files) {
    $Rel = ([IO.Path]::GetRelativePath($RootPath, $File.FullName) -replace '\\', '/')
    $Sha = (Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash
    $Items.Add([ordered]@{
        Path   = $Rel
        Length = [long]$File.Length
        Sha256 = $Sha
      })
  }
  return $Items.ToArray()
}

function Get-ManifestDigest {
  param ([object[]]$Items)

  if (!$Items -or !$Items.Count) { return '' }
  $Sb = [Text.StringBuilder]::new()
  foreach ($Item in $Items) {
    $null = $Sb.Append($Item.Path).Append('|').Append($Item.Length).Append('|').Append($Item.Sha256).Append("`n")
  }
  $Bytes = [Text.Encoding]::UTF8.GetBytes($Sb.ToString())
  return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))
}

function Invoke-OracleProcess {
  param (
    [Parameter(Mandatory)][string]$FileName,
    [Parameter(Mandatory)][string[]]$Arguments,
    [int]$TimeoutMs = 90000
  )

  $Psi = [Diagnostics.ProcessStartInfo]::new($FileName)
  $Psi.UseShellExecute = $false
  $Psi.CreateNoWindow = $true
  $Psi.RedirectStandardOutput = $true
  $Psi.RedirectStandardError = $true
  foreach ($Arg in $Arguments) { $Psi.ArgumentList.Add($Arg) }
  $Proc = [Diagnostics.Process]::Start($Psi)
  try {
    $OutTask = $Proc.StandardOutput.ReadToEndAsync()
    $ErrTask = $Proc.StandardError.ReadToEndAsync()
    if (!$Proc.WaitForExit($TimeoutMs)) {
      try { $Proc.Kill($true) } catch {}
      return [ordered]@{ ExitCode = -1; TimedOut = $true; Stdout = ''; Stderr = "Timed out after $TimeoutMs ms." }
    }
    $OutText = if ($OutTask.Wait(3000)) { $OutTask.GetAwaiter().GetResult() } else { '' }
    $ErrText = if ($ErrTask.Wait(3000)) { $ErrTask.GetAwaiter().GetResult() } else { '' }
    return [ordered]@{ ExitCode = $Proc.ExitCode; TimedOut = $false; Stdout = $OutText; Stderr = $ErrText }
  } finally {
    $Proc.Dispose()
  }
}

$Outcome = [ordered]@{
  Family                  = $Case.Family
  Status                  = 'Failed'
  Phase                   = 'Discovery'
  Plugin                  = $null
  RegisteredId            = $null
  FixtureSha256           = $null
  FixtureBytes            = 0L
  InspectSucceeded        = $false
  InspectJsonSerializable = $false
  InspectJsonError        = $null
  InspectScratchLeaks     = 0
  InspectLeakedFiles      = @()
  Identity                = $null
  HasExpandOperation      = $false
  CanExpandReported       = $null
  ExpandStatus            = 'Skipped'
  ExpandMs                = $null
  ExpandError             = $null
  ExpandFileCount         = 0
  ExpandTotalBytes        = 0L
  ExpandManifestSha256    = ''
  ExpandScratchLeaks      = 0
  OracleTool              = 'none'
  OracleStatus            = 'Skipped'
  OracleExitCode          = $null
  OracleFileCount         = 0
  OracleMatchedSha256     = 0
  OracleDumplingsOnly     = 0
  OracleOnly              = 0
  OracleNotes             = @()
  Detail                  = $null
}

$Scratch = [IO.Directory]::CreateDirectory((Join-Path $AttemptDirectory 'temp')).FullName
$env:TEMP = $env:TMP = $Scratch
$env:DUMPLINGS_TEST_OFFLINE = '1'
$env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
Remove-Item Env:NO_PROXY -ErrorAction Ignore
Set-Location -LiteralPath $Scratch
[Environment]::CurrentDirectory = $Scratch

try {
  $Outcome.Phase = 'Discovery'
  $StagePath = $null
  $OwnsStage = $false
  $Route = $null
  if ($Case.ReuseStagePath -and (Test-Path -LiteralPath (Join-Path $Case.ReuseStagePath 'Plugins') -PathType Container)) {
    $StagePlugins = Get-ChildItem -LiteralPath (Join-Path $Case.ReuseStagePath 'Plugins') -Directory -Filter 'Installer.*' | ForEach-Object {
      $M = Join-Path $_.FullName "$($_.Name).psd1"
      if (Test-Path -LiteralPath $M -PathType Leaf) {
        $Sp = (Import-PowerShellDataFile -LiteralPath $M).PrivateData.DumplingsInstallerPlugin
        if ($Sp) {
          [pscustomobject]@{
            Family = $_.Name -replace '^Installer\.', '' -replace '\.InProcess$', ''
            Plugin = $_.Name; RegisteredId = $Sp.Id; ManifestPath = $M
          }
        }
      }
    } | Where-Object Family -EQ $Case.Family | Sort-Object @{ e = { $_.Plugin -notlike '*.InProcess' } }, Plugin
    if ($StagePlugins) {
      $Route = @($StagePlugins)[0]
      $StagePath = $Case.ReuseStagePath
      $Staged = $Route.ManifestPath
    }
  }
  if (!$Route) {
    $Routes = @(Get-InstallerProfileRoutes $Case.Repository | Where-Object Family -EQ $Case.Family)
    $Available = @($Routes | Where-Object Kind -EQ 'NativeDescriptor' | Sort-Object @{ e = { $_.Plugin -notlike '*.InProcess' } }, Plugin)
    if (!$Available.Count) {
      $Outcome.Status = 'NoInProcessRoute'
      return
    }
    $Route = $Available[0]
  }
  $Outcome.Plugin = $Route.Plugin

  $Outcome.Phase = 'Fixture'
  $Fixture = [IO.Path]::GetFullPath((Join-Path $Case.FixtureRoot $Case.Pin.RelativePath))
  if (!(Test-Path -LiteralPath $Fixture -PathType Leaf)) {
    $Outcome.Status = 'FixtureMissing'
    $Outcome.Detail = $Fixture
    return
  }
  $Hash = (Get-FileHash -LiteralPath $Fixture -Algorithm SHA256).Hash
  $Outcome.FixtureSha256 = $Hash
  $Outcome.FixtureBytes = (Get-Item -LiteralPath $Fixture).Length
  if ($Hash -cne $Case.Pin.Sha256) {
    $Outcome.Status = 'FixtureHashMismatch'
    return
  }

  $Outcome.Phase = 'Stage'
  $ManifestRelativePath = "Plugins/$($Route.Plugin)/$($Route.Plugin).psd1"
  if ($StagePath) {
    $Spec = (Import-PowerShellDataFile -LiteralPath $Staged).PrivateData.DumplingsInstallerPlugin
    $RequiredServices = @($Spec.Requires | Where-Object { $_ })
  } else {
    $StagePath = Join-Path $AttemptDirectory 'stage'
    $OwnsStage = $true
    $Manifest = Join-Path $Case.Repository $Route.ManifestSource
    $Spec = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData.DumplingsInstallerPlugin
    $RequiredServices = @($Spec.Requires | Where-Object { $_ })
    $Plugins = @($Route.Plugin)
    if ($RequiredServices -ccontains 'advanced-installer-msi') { $Plugins += 'Installer.AdvancedInstaller' }
    if ($RequiredServices -ccontains 'installer.msi') { $Plugins += 'Installer.MSI' }
    $null = & (Join-Path $Case.Repository 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin $Plugins -Destination $StagePath
    $Staged = Join-Path $StagePath $ManifestRelativePath
  }

  $Outcome.Phase = 'Import'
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
  $StagedRegistry = Join-Path $StagePath 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
  Import-Module -Name ((Test-Path -LiteralPath $StagedRegistry -PathType Leaf) ? $StagedRegistry : $Case.RegistryModule) -ErrorAction Stop
  $Descriptor = Import-InstallerFamilyPlugin -Path $Staged -Service $Services
  $Outcome.RegisteredId = $Descriptor.Id
  $Outcome.HasExpandOperation = [bool]$Descriptor.Operations.Contains('Expand')
  $Registry = if ($Descriptor.Id -ceq 'advanced-installer') { New-InstallerFamilyRegistry -Plugin @($Descriptor) } else { $null }
  $Options = if ($Case.Pin.Options) { @{} + $Case.Pin.Options } else { @{} }

  $Outcome.Phase = 'Inspect'
  $Info = if ($Registry) {
    $Reply = Invoke-InstallerFamilyOperation -Registry $Registry -Family $Descriptor.Id -Path $Fixture -Options $Options
    if ($Reply.Applicability -cne 'match' -or $Reply.DiagnosticKind) {
      throw "Registry Inspect did not match: $($Reply.Applicability) $($Reply.DiagnosticKind) $($Reply.DiagnosticMessage)"
    }
    $Reply.Result
  } else {
    & $Descriptor.Operations.Inspect $Fixture $Options $null
  }
  $Outcome.InspectSucceeded = $true
  if ($Info.PSObject.Properties['CanExpand']) { $Outcome.CanExpandReported = [bool]$Info.CanExpand }

  $Outcome.Identity = [ordered]@{
    ProductCode    = [string]$Info.ProductCode
    UpgradeCode    = [string]$Info.UpgradeCode
    DisplayName    = [string]$Info.DisplayName
    DisplayVersion = [string]$Info.DisplayVersion
    Publisher      = [string]$Info.Publisher
    InstallerType  = [string]$Info.InstallerType
    Scope          = [string]$Info.Scope
    Architecture   = [string]$Info.Architecture
    Diagnostics    = @($Info.Diagnostics | Where-Object { $_ } | ForEach-Object { [string]$_.Id })
  }

  try {
    $JsonText = ConvertTo-Json -InputObject $Info -Depth 50 -WarningAction Stop
    [IO.File]::WriteAllText((Join-Path $AttemptDirectory 'inspect-metadata.json'), $JsonText)
    $Outcome.InspectJsonSerializable = $true
  } catch {
    $Outcome.InspectJsonSerializable = $false
    $Outcome.InspectJsonError = $_.Exception.Message
  }

  $LeakedAfterInspect = @(Get-ChildItem -LiteralPath $Scratch -Recurse -File -Force)
  $Outcome.InspectScratchLeaks = $LeakedAfterInspect.Count
  if ($LeakedAfterInspect.Count -gt 0) {
    $Outcome.InspectLeakedFiles = @($LeakedAfterInspect | Select-Object -First 20 | ForEach-Object { [IO.Path]::GetRelativePath($Scratch, $_.FullName) })
    # Clean scratch before Expand so ExpandScratchLeaks only measures Expand.
    Get-ChildItem -LiteralPath $Scratch -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
  }

  $DumplingsManifest = @()
  if (!$Case.SkipExpand -and $Outcome.HasExpandOperation) {
    $Outcome.Phase = 'Expand'
    $ExtractDir = [IO.Directory]::CreateDirectory((Join-Path $AttemptDirectory 'dumplings-extracted')).FullName
    $ExpandOptions = @{ DestinationPath = $ExtractDir }
    $Sw = [Diagnostics.Stopwatch]::StartNew()
    try {
      if ($Registry) {
        $null = Invoke-InstallerFamilyOperation -Registry $Registry -Family $Descriptor.Id -Operation 'Expand' -Path $Fixture -Options $ExpandOptions
      } else {
        $null = & $Descriptor.Operations.Expand $Fixture $ExpandOptions $null
      }
      $Sw.Stop()
      $Outcome.ExpandMs = $Sw.Elapsed.TotalMilliseconds
      $Outcome.ExpandStatus = 'Succeeded'
    } catch {
      $Sw.Stop()
      $Outcome.ExpandMs = $Sw.Elapsed.TotalMilliseconds
      $Outcome.ExpandStatus = 'Failed'
      $Outcome.ExpandError = $_.Exception.Message
    }
    $DumplingsManifest = @(Get-DirectoryFileManifest -RootPath $ExtractDir)
    $Outcome.ExpandFileCount = $DumplingsManifest.Count
    $TotalBytes = 0L
    foreach ($Item in $DumplingsManifest) { $TotalBytes += [long]$Item.Length }
    $Outcome.ExpandTotalBytes = $TotalBytes
    $Outcome.ExpandManifestSha256 = Get-ManifestDigest -Items $DumplingsManifest
    Write-InstallerProfileJson $DumplingsManifest (Join-Path $AttemptDirectory 'dumplings-files.json') -Depth 10
    $LeakedAfterExpand = @(Get-ChildItem -LiteralPath $Scratch -Recurse -File -Force)
    $Outcome.ExpandScratchLeaks = $LeakedAfterExpand.Count
    Remove-Item -LiteralPath $ExtractDir -Recurse -Force -ErrorAction SilentlyContinue
  } elseif (!$Outcome.HasExpandOperation) {
    $Outcome.ExpandStatus = 'NoExpandOperation'
  }

  if (!$Case.SkipOracle) {
    $Outcome.Phase = 'Oracle'
    $OracleDir = [IO.Directory]::CreateDirectory((Join-Path $AttemptDirectory 'oracle-extracted')).FullName
    $OracleManifest = @()
    $Notes = [Collections.Generic.List[string]]::new()
    try {
      switch ($Case.Family) {
        'Inno' {
          $Cmd = Get-Command 'innoextract' -ErrorAction SilentlyContinue
          if ($Cmd) {
            $Outcome.OracleTool = 'innoextract'
            $Res = Invoke-OracleProcess -FileName $Cmd.Source -Arguments @('--extract', '--silent', '--output-dir', $OracleDir, $Fixture)
            $Outcome.OracleExitCode = $Res.ExitCode
            $Outcome.OracleStatus = if ($Res.ExitCode -eq 0) { 'Succeeded' } else { 'Failed' }
            if ($Res.Stderr) { $Notes.Add($Res.Stderr.Trim().Substring(0, [Math]::Min(200, $Res.Stderr.Trim().Length))) }
            $OracleManifest = @(Get-DirectoryFileManifest -RootPath $OracleDir)
          }
        }
        'MSI' {
          $Cmd = Get-Command 'lessmsi' -ErrorAction SilentlyContinue
          if ($Cmd) {
            $Outcome.OracleTool = 'lessmsi'
            $PropRes = Invoke-OracleProcess -FileName $Cmd.Source -Arguments @('l', '-t', 'Property', $Fixture)
            if ($PropRes.ExitCode -eq 0 -and $PropRes.Stdout) {
              $OracleProps = @{}
              foreach ($Line in ($PropRes.Stdout -split "`r?`n")) {
                if ($Line -match '^([^,]+),(.*)$') {
                  $k = $Matches[1].Trim('"')
                  $v = $Matches[2].Trim('"')
                  $OracleProps[$k] = $v
                }
              }
              foreach ($Pair in @(
                  @('ProductCode', $Outcome.Identity.ProductCode),
                  @('UpgradeCode', $Outcome.Identity.UpgradeCode),
                  @('ProductVersion', $Outcome.Identity.DisplayVersion),
                  @('ProductName', $Outcome.Identity.DisplayName),
                  @('Manufacturer', $Outcome.Identity.Publisher)
                )) {
                $Expected = [string]$OracleProps[$Pair[0]]
                $Actual = [string]$Pair[1]
                if ($Expected -and $Actual -and $Expected -cne $Actual) {
                  $Notes.Add("MSI $($Pair[0]) mismatch: Dumplings='$Actual' vs lessmsi='$Expected'")
                }
              }
            }
            $Res = Invoke-OracleProcess -FileName $Cmd.Source -Arguments @('x', $Fixture, ($OracleDir + '\'))
            $Outcome.OracleExitCode = $Res.ExitCode
            $Outcome.OracleStatus = if ($Res.ExitCode -eq 0) { 'Succeeded' } else { 'Failed' }
            $OracleManifest = @(Get-DirectoryFileManifest -RootPath $OracleDir)
          }
        }
        'MSIX' {
          $Outcome.OracleTool = 'System.IO.Compression.ZipFile'
          Add-Type -AssemblyName System.IO.Compression.FileSystem
          [IO.Compression.ZipFile]::ExtractToDirectory($Fixture, $OracleDir)
          $Outcome.OracleExitCode = 0
          $Outcome.OracleStatus = 'Succeeded'
          $OracleManifest = @(Get-DirectoryFileManifest -RootPath $OracleDir)
        }
        default {
          $Cmd = Get-Command '7z' -ErrorAction SilentlyContinue
          if ($Cmd) {
            $Outcome.OracleTool = '7z'
            $Res = Invoke-OracleProcess -FileName $Cmd.Source -Arguments @('x', '-y', '-p', "-o$OracleDir", $Fixture)
            $Outcome.OracleExitCode = $Res.ExitCode
            $OracleManifest = @(Get-DirectoryFileManifest -RootPath $OracleDir)
            if ($Res.ExitCode -eq 0 -and $OracleManifest.Count -gt 0) {
              $Outcome.OracleStatus = 'Succeeded'
            } elseif ($OracleManifest.Count -gt 0) {
              $Outcome.OracleStatus = 'PartialOrWarning'
            } else {
              $Outcome.OracleStatus = 'NotSupportedBy7z'
            }
          }
        }
      }

      $Outcome.OracleFileCount = $OracleManifest.Count
      if ($OracleManifest.Count -gt 0) {
        Write-InstallerProfileJson $OracleManifest (Join-Path $AttemptDirectory 'oracle-files.json') -Depth 10
      }
      if ($DumplingsManifest.Count -gt 0 -and $OracleManifest.Count -gt 0) {
        $DSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($Item in $DumplingsManifest) { $null = $DSet.Add($Item.Sha256) }
        $OSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($Item in $OracleManifest) { $null = $OSet.Add($Item.Sha256) }
        $Matched = 0
        foreach ($H in $DSet) { if ($OSet.Contains($H)) { $Matched++ } }
        $Outcome.OracleMatchedSha256 = $Matched
        $Outcome.OracleDumplingsOnly = $DSet.Count - $Matched
        $Outcome.OracleOnly = $OSet.Count - $Matched
      }
      $Outcome.OracleNotes = $Notes.ToArray()
    } finally {
      Remove-Item -LiteralPath $OracleDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  }

  $Outcome.Status = 'Audited'
  $Outcome.Phase = 'Done'
} catch {
  $Outcome.Status = 'Failed'
  $Outcome.Detail = $_.Exception.Message
} finally {
  if ($OwnsStage -and $StagePath) { Remove-Item -LiteralPath $StagePath -Recurse -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $Scratch -Recurse -Force -ErrorAction SilentlyContinue
  Write-InstallerProfileJson $Outcome (Join-Path $AttemptDirectory 'audit.json') -Depth 14
}
