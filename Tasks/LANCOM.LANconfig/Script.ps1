param($Context)

$ExportLANCOMDownloadPage = Get-DumplingsTaskExport -From '#LANCOM' -Key 'LANCOMDownloadPage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportLANCOMDownloadPage.Links.Where({ try { $_.href.Contains('LANconfig') -and $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ExportLANCOMDownloadPage.Links.Where({ try { $_.href.EndsWith('.pdf') -and $_.href.Contains('RN') -and $_.href.Contains('LANtools') } catch {} }, 'First')[0].href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'LANCOM\LANtools\lanconf.cab' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'lanconf.cab'
  $InstallerFile2Extracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFile2Extracted}" $InstallerFile2 'lanconf.exe' | Out-Host
  $InstallerFile3 = Join-Path $InstallerFile2Extracted 'lanconf.exe'
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = ($InstallerFile3 | Read-FileVersionRawFromExe).ToString()
  Remove-Item -Path $InstallerFile2Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
