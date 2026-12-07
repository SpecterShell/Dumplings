param($Context)

# en-US
$Prefix = 'https://www.dreamsourcelab.com/download/'
$Object1 = Invoke-WebRequest -Uri $Prefix
# zh-CN
$PrefixCN = 'https://dreamsourcelab.cn/download/'
$Object2 = Invoke-WebRequest -Uri $PrefixCN

# x86 en-US
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86') -and $_.href -match 'DSView' } catch {} }, 'First')[0].href
}
$VersionX86 = [regex]::Match($InstallerX86.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# x64 en-US
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x64') -and $_.href -match 'DSView' } catch {} }, 'First')[0].href
}
$VersionX64 = [regex]::Match($InstallerX64.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# x86 zh-CN
$Context.CurrentState.Installer += $InstallerX86CN = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $PrefixCN $Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86') -and $_.href -match 'DSView' } catch {} }, 'First')[0].href
}
$VersionX86CN = [regex]::Match($InstallerX86CN.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# x64 zh-CN
$Context.CurrentState.Installer += $InstallerX64CN = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $PrefixCN $Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x64') -and $_.href -match 'DSView' } catch {} }, 'First')[0].href
}
$VersionX64CN = [regex]::Match($InstallerX64CN.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

if (@(@($VersionX86, $VersionX64, $VersionX86CN, $VersionX64CN) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 en-US version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 en-US version: ${VersionX64}"
  Write-DumplingsTaskLog -Context $Context -Message "x86 zh-CN version: ${VersionX86CN}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 zh-CN version: ${VersionX64CN}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = $Object1 | ConvertFrom-Html
    $Object4 = [System.IO.StringReader]::new(($Object3.SelectSingleNode("//h4[contains(text(), 'DSView Changelogs')]/following::text()[contains(., 'v$($TaskUpdate.CandidateState.Version)')][1]/ancestor::div[@class='wpb_wrapper']") | Get-TextContent))

    while ($Object4.Peek() -ne -1) {
      $String = $Object4.ReadLine()
      if ($String.Contains("v$($TaskUpdate.CandidateState.Version)")) {
        if ($String -match '(20\d{2}-\d{1,2}-\d{1,2})') {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
        }
        $null = $Object4.ReadLine()
        break
      }
    }
    if ($Object4.Peek() -ne -1) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while ($Object4.Peek() -ne -1) {
        $String = $Object4.ReadLine()
        if ($String -notmatch '^v\d+(\.\d+)+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    $Object4.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object5 = $Object2 | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object5.SelectSingleNode("//h2[contains(., 'DSView') and contains(., '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[contains(@class, "vc_separator")][1]') ?? $ReleaseNotesTitleNode).SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
