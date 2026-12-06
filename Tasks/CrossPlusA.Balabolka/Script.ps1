param($Context)

# Version
$Context.CurrentState.Version = (Invoke-WebRequest -Uri 'http://www.cross-plus-a.com/balabolka.txt').Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  NestedInstallerType = 'exe'
  InstallerUrl        = 'https://www.cross-plus-a.com/balabolka.zip'
}
$Context.CurrentState.Installer += [ordered]@{
  NestedInstallerType = 'portable'
  InstallerUrl        = 'https://www.cross-plus-a.com/balabolka_portable.zip'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://www.cross-plus-a.com/changelog.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String -match "v$([regex]::Escape($Context.CurrentState.Version))") {
        try {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = [regex]::Match($String, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
        } catch {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
        }
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch 'v\d+(\.\d+){3,}') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
