param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.artweaver.de/en/download' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@class="mt-5" and contains(., "Artweaver Plus")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.InnerText, 'Version: (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.artweaver.de/direct/ArtweaverPlus.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match($Object2.InnerText, '(\d{1,2}\.\d{1,2}\.20\d{2})').Groups[1].Value,
      'dd.MM.yyyy',
      $null
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = 'https://www.artweaver.de/en/changelog'
    }

    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl
    $ReleaseNotesLink = $Object3.Links.Where({ try { $_.outerHTML -match "Artweaver $($TaskUpdate.CandidateState.Version)" } catch {} }, 'First')
    if ($ReleaseNotesLink) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl $ReleaseNotesLink[0].href
      }

      $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4.SelectNodes('//*[@class="section-title"]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
$SkipMajorMismatch = $TaskUpdate.ShouldSubmit -and ($TaskUpdate.CandidateState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[2])
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SkipSubmit:$SkipMajorMismatch
if ($SkipMajorMismatch) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
}
