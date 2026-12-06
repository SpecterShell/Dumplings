param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://q.qq.com/wiki/tools/devtool/stable.html' | ConvertFrom-Html
$ReleaseNotesTitleNode = $Object1.SelectSingleNode('//div[@class="content__default"]/h2[1]')

# Version
$Context.CurrentState.Version = $ReleaseNotesTitleNode.SelectSingleNode('./text()').InnerText.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ReleaseNotesTitleNode.SelectSingleNode('./following::a[contains(@href, ".exe")][1]').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
      if (-not $Node.SelectSingleNode('.//a[contains(@href, ".exe") or contains(@href, ".dmg")]')) {
        $Node
      }
    }
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
