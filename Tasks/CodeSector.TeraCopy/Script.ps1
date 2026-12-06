param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://codesector.com/updates/teracopy.txt' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Update.Version

# RealVersion
$Context.CurrentState.RealVersion = $Object1.Update.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.Update.URL.Replace('//codesector.nyc3.cdn.digitaloceanspaces.com/', '//codesector.com/files/')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Update.URL.Replace('//codesector.nyc3.cdn.digitaloceanspaces.com/', '//codesector.com/files/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.Update.ReleaseDate, 'dd/MM/yyyy', $null).Tostring('yyyy-MM-dd')

    # ReleaseNotes (en-US)
    $ReleaseNotesList = [ordered]@{}
    if ($Object1.Update.Contains('Feature')) {
      $ReleaseNotesList['New Features'] = $Object1.Update.GetEnumerator().Where({ $_.Name.StartsWith('Feature') }).ForEach({ $_.Value })
    }
    if ($Object1.Update.Contains('Enhancement')) {
      $ReleaseNotesList['Enhancements'] = $Object1.Update.GetEnumerator().Where({ $_.Name.StartsWith('Enhancement') }).ForEach({ $_.Value })
    }
    if ($Object1.Update.Contains('BugFix')) {
      $ReleaseNotesList['Fixed Bugs'] = $Object1.Update.GetEnumerator().Where({ $_.Name.StartsWith('BugFix') }).ForEach({ $_.Value })
    }
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesList.GetEnumerator().ForEach({ "$($_.Name)`n$($_.Value | ConvertTo-UnorderedList)" }) -join "`n`n" | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
