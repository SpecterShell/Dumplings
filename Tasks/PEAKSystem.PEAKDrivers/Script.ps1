param($Context)

$ReadVersionFromZip = {
  param([string]$Path)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'PeakOemDrv.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'PeakOemDrv.exe'
    $InstallerFile2 | Read-ProductVersionFromExe
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri 'https://www.peak-system.com/quick/DrvSetup'
}

$TrackingOptions = @{
  Validator                  = 'LastModified'
  SkipOlderLastModified      = $true
  SkipOlderLastModifiedScope = 'AnyUrl'
  ReadVersion                = {
    param($Path)
    & $ReadVersionFromZip $Path
  }.GetNewClosure()
}
if ($Context.LastState -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModified'])) {
  $TrackingOptions['LegacyBaseline'] = @(@{ Validator = 'LastModified'; Values = @($Context.LastState['LastModified']) })
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking $TrackingOptions
if ($Result.NeedsMetadata) {
  # ProductCode
  $Version = $Result.CandidateState.Version
  $Result.CandidateState.Installer[0]['ProductCode'] = "PEAK-Drivers $($Version.Split('.')[0..2] -join '.') ${Version}"
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
