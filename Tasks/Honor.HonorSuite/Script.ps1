param($Context)

$ExportHonorSuite = Get-DumplingsTaskExport -From '#Honor.HonorSuite' -Key 'HonorSuite'
$ExportHonorSuiteCN = Get-DumplingsTaskExport -From '#Honor.HonorSuite#CN' -Key 'HonorSuiteCN'

$Object1 = Invoke-WebRequest -Uri 'https://www.hihonor.com/cn/tech/honor-suite/' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('//*[@class="section1"]/div[1]/div[2]/p[1]/span[1]').InnerText,
  'V([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $Object1.SelectSingleNode('//*[@class="section1"]/div[1]/div[2]/div[1]/a[1]').Attributes['href'].Value
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "Software\HonorSuite_$($Context.CurrentState.Version).exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
      $Object1.SelectSingleNode('//*[@class="section1"]/div[1]/div[2]/p[1]/span[1]').InnerText,
      '(\d{4}\.\d{1,2}\.\d{1,2})'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    if (($null -ne $ExportHonorSuite) -and $ExportHonorSuite.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportHonorSuite[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportHonorSuite[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } elseif (($null -ne $ExportHonorSuiteCN) -and $ExportHonorSuiteCN.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportHonorSuiteCN[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportHonorSuiteCN[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
