param($Context)

$ExportNeocomSoftwareDownloadPage = Get-DumplingsTaskExport -From '#NeocomSoftware' -Key 'NeocomSoftwareDownloadPage'

$InstallerUrl = $ExportNeocomSoftwareDownloadPage.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('TRBOnet.Watch') } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType       = 'zip'
  NestedInstallerType = 'exe'
  InstallerUrl        = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
  $TaskUpdate.CandidateState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.Name.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\') })
  $ZipFile.Dispose()
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath
  try {
    # RealVersion
    Import-DumplingsPlugin 'Installer.AdvancedInstaller'
    $TaskUpdate.CandidateState.RealVersion = (Get-AdvancedInstallerMsiInfo -Path $InstallerFile2 -Name 'msi.x64.msi').DisplayVersion
  } finally {
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
