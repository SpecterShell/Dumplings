param($Context)

$ReadVersionFromZip = {
  param([string]$Path)
  $InstallerFileExtracted = New-TempFolder
  try {
    7z.exe x -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'Display_Portal_win\setup.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'Display_Portal_win\setup.exe' -Resolve
    $InstallerFile2 | Read-ProductVersionFromExe
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
  }
}

$Prefix = 'https://www.viewsonic.com/global/products/lcd/ViewSonic%20Display%20Portal'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match '_win' } catch {} }, 'First')[0].href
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
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
