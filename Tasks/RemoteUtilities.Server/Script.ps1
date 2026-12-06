param($Context)

$Prefix = 'https://www.remoteutilities.com/download/'
$Object1 = curl -fSsLA $DumplingsInternetExplorerUserAgent $Prefix | Join-String -Separator "`n" | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Where({ try { $_.href -match 'server-(\d+(?:\.\d+)+)\.exe$' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = $Matches[1]

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = curl -fSsLA $DumplingsInternetExplorerUserAgent 'https://www.remoteutilities.com/product/release-notes.php' | Join-String -Separator "`n" | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), 'RU Server $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) {
        if ($Node.InnerText -match 'Released on ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } elseif (-not $Node.InnerText.Contains('Platform')) {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = curl -fSsLA $DumplingsInternetExplorerUserAgent 'https://www.remoteutilities.com/zh-Hans/product/release-notes.php' | Join-String -Separator "`n" | ConvertFrom-Html

    $ReleaseNotesCNTitleNode = $Object3.SelectSingleNode("//h2[contains(text(), 'RU Server $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesCNTitleNode) {
      $ReleaseNotesCNNodes = for ($Node = $ReleaseNotesCNTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) {
        if ($Node.InnerText -match '发布日期 (20\d{2}年\d{1,2}月\d{1,2}日)') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime ??= $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } elseif (-not $Node.InnerText.Contains('平台：')) {
          $Node
        }
      }
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
