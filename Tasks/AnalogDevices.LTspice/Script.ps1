param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://LTspice.analog.com/download/updates.txt' | Read-ResponseContent -Encoding 'windows-1252' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Update.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Update.URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.Update.ReleaseDate, 'dd/MM/yyyy', $null).Tostring('yyyy-MM-dd')

    # ReleaseNotes (en-US)
    $ReleaseNotesList = [ordered]@{}
    if ($Object1.Update.Contains('Feature')) {
      $ReleaseNotesList['New Features'] = $Object1.Update.GetEnumerator().Where({ $_.Name -match '^Feature\d*$' }).ForEach({ $_.Value })
    }
    if ($Object1.Update.Contains('Enhancement')) {
      $ReleaseNotesList['Enhancements'] = $Object1.Update.GetEnumerator().Where({ $_.Name -match '^Enhancement\d*$' }).ForEach({ $_.Value })
    }
    if ($Object1.Update.Contains('BugFix')) {
      $ReleaseNotesList['Fixed Bugs'] = $Object1.Update.GetEnumerator().Where({ $_.Name -match '^BugFix\d*$' }).ForEach({ $_.Value })
    }
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesList.GetEnumerator() | ForEach-Object -Process { "$($_.Name)`n$($_.Value -join "`n" )" } | Join-String -Separator "`n`n" | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
