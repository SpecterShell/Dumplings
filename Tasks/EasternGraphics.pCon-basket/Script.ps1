param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download-center.pcon-solutions.com/?feed=rss2&cat=20' | Where-Object -FilterScript { $_.title -match 'pCon\.basket \d+(?:\.\d+)+' } | Select-Object -First 1

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.title, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://downloads.pcon-solutions.com/pCon/basket/release/$($Context.CurrentState.Version)/p-bk_$($Context.CurrentState.Version)_Installer.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://docs.pcon-solutions.com/pCon/basket/release/$($TaskUpdate.CandidateState.Version)/pCon.basket_Sales-History_$($TaskUpdate.CandidateState.Version)_en.pdf"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'pCon.basket_installer.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'pCon.basket_installer.exe'
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile2 -Name 'pCon.basket.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
