param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.studio3t.com/win-x64/updates.xml'

# Version
$Context.CurrentState.Version = $Object1.updateDescriptor.entry.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.studio3t.com/studio-3t/windows/$($Context.CurrentState.Version)/studio-3t-x64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://files.studio3t.com/changelog/changelog.txt'
    }

    $ReleaseNotesUrl = "https://studio3t.com/whats-new/release-$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '-')/"
    Invoke-WebRequest -Uri $ReleaseNotesUrl -Method Head | Out-Null

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://files.studio3t.com/changelog/changelog.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String -match "^$([regex]::Escape($TaskUpdate.CandidateState.Version))") {
        try {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($String, '(\d{1,2}-[a-zA-Z]+-20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
        } catch {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
        }
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^\d+(\.\d+)+ ') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
