param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.privateinternetaccess.com/clients/desktop/release'

if ($Object1.latest_version_piax.windows_x64.version -ne $Object1.latest_version_piax.windows_x86.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.latest_version_piax.windows_x86.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.latest_version_piax.windows_x64.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.latest_version_piax.windows_x64.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.latest_version_piax.windows_x86.download
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.latest_version_piax.windows_x64.download
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = 'https://www.privateinternetaccess.com/pages/changelog'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//article[@class='changelog-release']/h3[contains(text(), 'v$($Context.CurrentState.Version.Split('+')[0])')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match(
        $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::h4[contains(text(), "Release Date")]').InnerText,
        '([a-zA-Z]+\W+\d{1,2}\W+\d{4})'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::*[@class="log-list"]') | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl + '#v' + $Context.CurrentState.Version.Split('+')[0]
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
