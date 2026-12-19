param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.twinkstar.com/' -UserAgent 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl = $Object1.SelectSingleNode('//a[contains(@class, "download-win")]').Attributes['href'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrl.Replace('.exe', '32.exe')
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'v([\d\.]+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.SelectSingleNode('//a[contains(@class, "download-win")]//div[@class="download-date"][2]').InnerText.Trim() | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://bbs.twinkstar.com/forum.php?mod=viewthread&tid=4227' | ConvertFrom-Html

    $PostNode = $Object2.SelectSingleNode("//*[@id='postmessage_14664']")
    $ReleaseNotesLines = [System.Collections.Generic.List[string]]::new()
    $FoundVersion = $false
    if ($PostNode) {
      foreach ($Line in ($PostNode.InnerText -split "`r?`n")) {
        $Text = $Line.Trim()
        if (-not $Text) { continue }
        if (-not $FoundVersion) {
          if ($Text -match [regex]::Escape($TaskUpdate.CandidateState.Version)) { $FoundVersion = $true }
          continue
        }
        if ($Text -match '下载地址') { break }
        $ReleaseNotesLines.Add($Text)
      }
    }
    if ($ReleaseNotesLines.Count -gt 0) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesLines -join "`n"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
