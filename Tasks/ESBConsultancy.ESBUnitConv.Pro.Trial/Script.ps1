param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.esbconsult.com/esbcalc/esbunitconvpro.htm'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and -not $_.href.Contains('port') -and -not $_.href.Contains('nosetup') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'ESBUnitConv&trade; Pro Trial v(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object1.Content, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFile2 = $InstallerFile | Expand-TempArchive -CollisionAction Rename | Join-Path -ChildPath 'esbunitconv_setup.exe'
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile2 | Read-ProductVersionFromExe
  Remove-Item -Path $InstallerFile2 -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
