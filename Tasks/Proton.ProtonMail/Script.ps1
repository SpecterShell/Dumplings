param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://proton.me/download/mail/windows/version.json' | Read-ResponseContent | ConvertFrom-Json -AsHashtable).Releases.Where({ $_.CategoryName -eq 'Stable' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://proton.me/download/mail/windows/$($Context.CurrentState.Version)/ProtonMail-desktop.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.ReleaseNotes | ForEach-Object -Process {
        $TypeName = switch ($_.Type) {
          'Improvement' { 'Improvements' }
          'Fix' { 'Bug Fixes' }
          'Feature' { 'New Features' }
          Default { $_ }
        }
        "${TypeName}`n$($_.Notes | ConvertTo-UnorderedList)"
      } | Join-String -Separator "`n" | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
