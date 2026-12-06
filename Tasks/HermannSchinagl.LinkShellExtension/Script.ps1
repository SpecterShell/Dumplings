param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://schinagl.priv.at/nt/hardlinkshellext/hardlinkshellext.html' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('/html/body/table/tr[2]/td/div/i').InnerText,
  'Version ([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://schinagl.priv.at/nt/hardlinkshellext/save/$($Context.CurrentState.Version.Replace('.', ''))/HardLinkShellExt_win32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://schinagl.priv.at/nt/hardlinkshellext/save/$($Context.CurrentState.Version.Replace('.', ''))/HardLinkShellExt_X64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesTitleNode = $Object1.SelectSingleNode("/html/body/table/tr[54]/td[2]/table/tr[contains(./td[2]/text()[1], '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesTitleNode.SelectSingleNode('./td[1]/a').InnerText.Trim() | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./td[2]/text()[1]/following-sibling::*') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
