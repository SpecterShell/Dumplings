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
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  Import-DumplingsPlugin 'Installer.Inno'
  $InstallerFile2 = Expand-InnoInstaller -Path $InstallerFile -DestinationPath $InstallerFileExtracted -Name 's199apro.exe'
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-FileVersionFromExe
  # InstallerSha256
  $TaskUpdate.CandidateState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
