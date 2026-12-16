param($Context)

$ExportHiSuite = Get-DumplingsTaskExport -From '#Huawei.HiSuite' -Key 'HiSuite'
$ExportHiSuiteCN = Get-DumplingsTaskExport -From '#Huawei.HiSuite#CN' -Key 'HiSuiteCN'

# Global
$Object1 = Invoke-WebRequest -Uri 'https://consumer.huawei.com/en/support/hisuite/' | ConvertFrom-Html
$Version1 = [regex]::Match(
  $Object1.SelectSingleNode('//div[@class="link-box"]/div[@class="link-item"][1]/p[@class="disc"]').InnerText,
  'V([\d\.]+)'
).Groups[1].Value

# China
$Object2 = Invoke-WebRequest -Uri 'https://consumer.huawei.com/cn/support/hisuite/' | ConvertFrom-Html
$Version2 = [regex]::Match(
  $Object2.SelectSingleNode('//div[@class="tab-des-con"]/div[@class="item-con"][2]/ul/li[1]/p[@class="txt"]').InnerText,
  'V([\d\.]+)'
).Groups[1].Value

if ($Version1 -ne $Version2) {
  Write-DumplingsTaskLog -Context $Context -Message "Global version: ${Version1}"
  Write-DumplingsTaskLog -Context $Context -Message "China version: ${Version2}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Version1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//div[@class="link-box"]/div[@class="link-item"][1]/a').Attributes['href'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  InstallerUrl    = $Object2.SelectSingleNode('//div[@class="tab-des-con"]/div[@class="item-con"][2]/ul/li[1]/a').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
      $Object1.SelectSingleNode('//div[@class="link-box"]/div[@class="link-item"][1]/p[@class="disc"]').InnerText,
      '(\d{4}\.\d{1,2}\.\d{1,2})'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    if (($null -ne $ExportHiSuite) -and $ExportHiSuite.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportHiSuite[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportHiSuite[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } elseif (($null -ne $ExportHiSuiteCN) -and $ExportHiSuiteCN.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportHiSuiteCN[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportHiSuiteCN[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
