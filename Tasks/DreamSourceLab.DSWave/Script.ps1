param($Context)

$Prefix = 'https://dreamsourcelab.cn/download/'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += $InstallerX64CN = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x64') -and $_.href -match 'DSWave' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerX64CN.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = $Object1 | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(., 'DSWave') and contains(., '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[contains(@class, "vc_separator")][1]') ?? $ReleaseNotesTitleNode).SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
