param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/Yubico/yubikey-manager-qt/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^yubikey-manager-qt-'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://developers.yubico.com/yubikey-manager-qt/Releases/yubikey-manager-qt-$($Context.CurrentState.Version)-win32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://developers.yubico.com/yubikey-manager-qt/Releases/yubikey-manager-qt-$($Context.CurrentState.Version)-win64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("/ul/li/text()[contains(string(), '$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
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
