param($Context)

$ExportPlenomDownloadPage = Get-DumplingsTaskExport -From '#Plenom' -Key 'PlenomDownloadPage' | ConvertFrom-Html

$Object1 = $ExportPlenomDownloadPage.SelectSingleNode('//ul[@class="live-search-list"]/li/a[contains(.,"Cisco WebEx Windows")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.innerText, 'Version: (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.plenom.com/download/208271/'
}
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.plenom.com/download/208271/'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = New-TempFile
  curl -fsSLA $DumplingsInternetExplorerUserAgent -o $InstallerFile $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Out-Host
  $InstallerFileExtracted = New-TempFolder
  7z.exe x -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'Busylight4WebexSetup.msi' 'Busylight4WebexSetup64.msi' | Out-Host
  # x86
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'Busylight4WebexSetup.msi'
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  # x64
  $InstallerFile3 = Join-Path $InstallerFileExtracted 'Busylight4WebexSetup64.msi'
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.innerText, 'Date: (\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd' -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
