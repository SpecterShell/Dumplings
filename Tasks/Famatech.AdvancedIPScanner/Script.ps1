param($Context)

# $Object1 = (Invoke-WebRequest -Uri 'https://www.advanced-ip-scanner.com/checkupdate.php').Content
$Object1 = Invoke-WebRequest -Uri 'https://www.advanced-ip-scanner.com/download/' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = $Object1.SelectSingleNode('//a[@class="download_link" and contains(@href, "Advanced_IP_Scanner")]').Attributes['href'].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd '-t#' -o"${InstallerFileExtracted}" $InstallerFile '2.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted '2.msi'
  # AppsAndFeaturesEntries
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $TaskUpdate.CandidateState.Installer[0]['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromMsi
      UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi
      InstallerType = 'wix'
    }
  )
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
