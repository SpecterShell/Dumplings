param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.proware-cpa.biz/demos/s199apro/index.html' | ConvertFrom-Html

# ReleaseTime
$Context.CurrentState.ReleaseTime = Get-Date -Date "$($Object1.SelectSingleNode('//date-win').InnerText) $($Object1.SelectSingleNode('//date-win-offset').InnerText)" -AsUTC

# Version
$Context.CurrentState.Version = $Context.CurrentState.ReleaseTime.ToString('yyyy-MM-ddTHH:mm:ssZ')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://' + $Object1.SelectSingleNode('//url').InnerText + $Object1.SelectSingleNode('//file-win').InnerText
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  $InstallerFile2 = Expand-InnoInstaller -Path $InstallerFile -DestinationPath $InstallerFileExtracted -Name 's199apro.exe'
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile2 | Read-FileVersionFromExe
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
