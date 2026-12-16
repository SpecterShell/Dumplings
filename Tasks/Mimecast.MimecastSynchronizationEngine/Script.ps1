param($Context)

$ExportMimecastDownloadPage = Get-DumplingsTaskExport -From '#Mimecast' -Key 'MimecastDownloadPage' | ConvertFrom-Html

$Link = $ExportMimecastDownloadPage.SelectSingleNode('//tr[contains(./td[1], "Mimecast Synchronization Engine")]/td[2]//a')

# Version
$Context.CurrentState.Version = [regex]::Match($Link.InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'nullsoft'
  InstallerUrl        = $Link.Attributes['href'].Value | ConvertTo-HtmlDecodedText
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
      $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
      $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
      $Installer['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.exe') }, 'First')[0].FullName.Replace('/', '\') })
      $ZipFile.Dispose()
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
