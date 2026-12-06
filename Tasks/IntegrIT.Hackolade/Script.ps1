param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://hackolade.com/versionInfo/versioninfo.json').Content | ConvertFrom-Json -AsHashtable

# Version
$Context.CurrentState.Version = ($Object1.versions.GetEnumerator() | Sort-Object -Property { [ChunkVersion]$_.Key } -Bottom 1).Value.Where({ $_.os -eq 'windows' }, 'First')[0].version[@('major', 'minor', 'revisionNumber')] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://s3-eu-west-1.amazonaws.com/hackolade/previous/v$($Context.CurrentState.Version)/Hackolade-win64-setup-signed.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://hackolade.com/versionInfo/ReadMe.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String -match "^New features in v$([regex]::Escape($Context.CurrentState.Version))") {
        if ($String -match '(\d{1,2}-[a-zA-Z]+-20\d{2})') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = $Matches[1].Replace('Sept', 'Sep') | Get-Date -Format 'yyyy-MM-dd'
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
        }
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^New features in v\d+(\.\d+)+') {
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
