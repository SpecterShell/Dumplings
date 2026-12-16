param($Context)

$ExportEasyMorph = Get-DumplingsTaskExport -From '#EasyMorph.EasyMorph' -Key 'EasyMorph'

$Prefix = 'https://easymorph.com/download/all-downloads'
$Object1 = Invoke-WebRequest -Uri $Prefix
$Link = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('EasyMorph.') -and $_.href -match 'Setup' } catch {} }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Link.href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Link.outerHTML, 'EasyMorph Desktop v(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'EasyMorph.Setup.exe' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'EasyMorph.Setup.exe'
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromExe
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    if (($null -ne $ExportEasyMorph) -and $ExportEasyMorph.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ExportEasyMorph[$TaskUpdate.CandidateState.Version].ReleaseTime | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportEasyMorph[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
