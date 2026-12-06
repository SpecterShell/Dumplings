param($Context)

$Object1 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://api.getfiddler.com/fc/latest?meta=true').RawContentStream)

# Version
$Context.CurrentState.Version = (0..3 | ForEach-Object -Process { $Object1.ReadLine() }) -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://api.getfiddler.com/fc/latest?meta=false' -Method GET
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # ReleaseNotesUrl
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'ReleaseNotesUrl'
    Value = "https://www.telerik.com/support/whats-new/fiddler/release-history/fiddler-v$($Context.CurrentState.Version.Split('.')[0..2] -join '.')"
  }

  try {
    while (-not $Object1.EndOfStream) {
      $String = $Object1.ReadLine()
      if ($String.StartsWith($Context.CurrentState.Version)) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
          [regex]::Match($String, '\[(\d{1,2}/\d{1,2}/\d{4})\]').Groups[1].Value,
          'dd/MM/yyyy',
          $null
        ).ToString('yyyy-MM-dd')

        break
      }
    }
    if (-not $Object1.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object1.EndOfStream) {
        $String = $Object1.ReadLine()
        if ($String -notmatch '^\d+\.\d+\.\d+\.\d+') {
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
