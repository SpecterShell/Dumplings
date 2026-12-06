param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/quick-lint/quick-lint-js/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msix'
  InstallerUrl  = "https://c.quick-lint-js.com/releases/$($Context.CurrentState.Version)/windows/quick-lint-js.msix"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'zip'
  InstallerUrl  = "https://c.quick-lint-js.com/releases/$($Context.CurrentState.Version)/manual/windows-x86.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'zip'
  InstallerUrl  = "https://c.quick-lint-js.com/releases/$($Context.CurrentState.Version)/manual/windows.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm'
  InstallerType = 'zip'
  InstallerUrl  = "https://c.quick-lint-js.com/releases/$($Context.CurrentState.Version)/manual/windows-arm.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'zip'
  InstallerUrl  = "https://c.quick-lint-js.com/releases/$($Context.CurrentState.Version)/manual/windows-arm64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      if ($ReleaseNotesObject.SelectSingleNode('/p[.//a/text()="Downloads"]')) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject.SelectNodes('/p[.//a/text()="Downloads"]/following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
