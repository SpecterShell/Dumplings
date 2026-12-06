param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.irfanview.com/checkversion.php' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = $Object1.SelectSingleNode('/html/body/b[1]').InnerText.Trim().PadRight(4, '0')

# Installer
# The links on the homepage requires referer. Use TechSpot mirror for the links.
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://files02.tchspt.com/down/iview$($Context.CurrentState.Version.Replace('.', ''))_setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://files02.tchspt.com/down/iview$($Context.CurrentState.Version.Replace('.', ''))_x64_setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.irfanview.com/main_history.htm' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='inner-content']/h3[contains(text(), 'Version $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match(
        $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::p').InnerText,
        '(\d{4}-\d{1,2}-\d{1,2})'
      ).Groups[1].Value

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::ul') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
