param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.thorlabs.com/api/software_pages/check_updates?ItemID=SA201B' | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.ItemID.SoftwarePkg.VersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.ItemID.SoftwarePkg.DownloadLink.Replace('//thin01mstroc282prod.dxcloud.episerver.net/', '//media.thorlabs.com/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.ItemID.SoftwarePkg.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'SA201B_Software_Package\Components\SA201B\SA201B_Setup.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'SA201B_Setup.exe'
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile2 -Name 'SA201B.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
