param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://radiosky.com/spec/spectrographnews.txt'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Latest Spectrograph version: (\d+(?:\.\d+)+)').Groups[1].Value -replace '\d+', { ([int]$_.Value).ToString() }

$Object2 = [System.IO.StreamReader]::new($Object1.RawContentStream)

while (-not $Object2.EndOfStream) {
  $String = $Object2.ReadLine()
  if ($String.StartsWith("Version $($Context.CurrentState.Version)")) {
    break
  }
}
if (-not $Object2.EndOfStream) {
  $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
  while (-not $Object2.EndOfStream) {
    $String = $Object2.ReadLine()
    if ($String -match '^https?://') {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerUrl = $String | ConvertTo-Https
      }
    } elseif ($String -match '^_+$') {
      break
    } elseif ($String -notmatch 'Double\W+Click') {
      $ReleaseNotesObjects.Add($String)
    }
  }
  # ReleaseNotes (en-US)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotes'
    Value  = $ReleaseNotesObjects | Format-Text
  }
} else {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
}

try {
  $Object2.Close()
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match($Object1.Content, 'Spectrograph News (\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
      'MM/dd/yyyy',
      $null
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
