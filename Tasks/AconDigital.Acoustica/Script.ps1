param($Context)

$Feed = [xml](Invoke-WebRequest -Uri 'https://acondigital.com/updates/acoustica_8.xml').Content
$Entry = $Feed.UPDATES.UPDATE | Select-Object -First 1

# Version
$Context.CurrentState.Version = $Entry.version

# Installer
$X64Url = $Entry.'win-installer' | ConvertTo-UnescapedUri
$X86Url = $X64Url -replace 'Acoustica_Win64_', 'Acoustica_Win32_'
$null = Invoke-WebRequest -Uri $X86Url -Method Head

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = $X86Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $ChangelogUrl = $Entry.changelog
    if ($ChangelogUrl) {
      $SectionId = "v-$($Update.CandidateState.Version.Replace('.', '-'))"
      $Document = Invoke-WebRequest -Uri $ChangelogUrl | ConvertFrom-Html
      $Section = $Document.SelectSingleNode("//section[@id='$SectionId']")
      if ($Section) {
        $DateNode = $Section.SelectSingleNode(".//span[contains(@class,'date')]")
        if ($DateNode -and $DateNode.InnerText.Trim() -match '^\d{4}-\d{2}-\d{2}$') {
          # ReleaseTime
          $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($DateNode.InnerText.Trim(), 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal')
        }

        # ReleaseNotesUrl (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = "$ChangelogUrl#$SectionId"
        }

        $NotesNodes = $Section.SelectNodes('./h3 | ./ul')
        if ($NotesNodes) {
          $ReleaseNotes = $NotesNodes | Get-TextContent | Format-Text
          if ($ReleaseNotes.Length -le 10000) {
            # ReleaseNotes (en-US)
            $Update.CandidateState.Locale += [ordered]@{
              Locale = 'en-US'
              Key    = 'ReleaseNotes'
              Value  = $ReleaseNotes
            }
          } else {
            Write-DumplingsTaskLog -Context $Context -Level Warning -Message "ReleaseNotes (en-US) exceeds 10000 chars ($($ReleaseNotes.Length)) for version $($Update.CandidateState.Version)"
          }
        }
      } else {
        # ReleaseNotesUrl (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $ChangelogUrl
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
