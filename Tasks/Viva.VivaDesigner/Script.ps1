param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://viva.systems/download/?wpdmdl=8052' -Method Head -ConnectionTimeoutSeconds 90
$Filename = [regex]::Match($Object1.Headers.'Content-Disposition', 'filename="?([^";]+)"?').Groups[1].Value

# Version
$Context.CurrentState.Version = [regex]::Match($Filename, '(\d+(?:\.\d+)+)').Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'msi'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "$($Filename | Split-Path -LeafBase)\$($Filename | Split-Path -LeafBase).msi" })
  InstallerUrl         = 'https://viva.systems/download/?wpdmdl=8052'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe x -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
