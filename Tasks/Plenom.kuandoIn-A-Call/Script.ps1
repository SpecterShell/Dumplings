param($Context)

$ExportPlenomDownloadPage = Get-DumplingsTaskExport -From '#Plenom' -Key 'PlenomDownloadPage' | ConvertFrom-Html

$Object1 = $ExportPlenomDownloadPage.SelectSingleNode('//ul[@class="live-search-list"]/li/a[contains(.,"kuando In-A-Call") and not(contains(.,"MacOS"))]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.innerText, 'Version: (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.plenom.com/download/362460'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = New-TempFile
  curl -fsSLA $DumplingsInternetExplorerUserAgent -o $InstallerFile $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Out-Host
  $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
  $InstallerFileExtracted = New-TempFolder
  # x86
  $InstallerX86['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.msi') -and $_.FullName -notmatch '64bit' }, 'First')[0].FullName.Replace('/', '\') })
  7z.exe x -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile $InstallerX86.NestedInstallerFiles[0].RelativeFilePath | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted $InstallerX86.NestedInstallerFiles[0].RelativeFilePath
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  $ZipFile.Dispose()
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.innerText, 'Date: (\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd' -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
