param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.netsurf-browser.org/downloads/windows/' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//p[contains(@class, "downloadfirst")]/a')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.InnerText, 'NetSurf (\d+(?:\.\d+)+) for Windows').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version + '.0'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-RestMethod -Uri 'https://download.netsurf-browser.org/netsurf/releases/ChangeLog.txt' | Convert-MarkdownToHtml

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h2[contains(text(), 'NetSurf $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for the version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
