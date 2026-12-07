param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://fastcopy.jp/fastcopy-update2.dat').Split(':')

# Version
$Context.CurrentState.Version = $Object1[$Object1.IndexOf('ver') + 2]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://$($Object1[$Object1.IndexOf('sites') + 3])$($Object1[$Object1.IndexOf('path') + 2])"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Object1[$Object1.IndexOf('time') + 2], 'yyyyMMddHHmmss', $null) | ConvertTo-UtcDatetime -Id 'Tokyo Standard Time'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://fastcopy.jp/help/fastcopy_eng.htm' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//h2[@id='history']/following-sibling::div[@class='help_section'][1]/table/tr[./td[1]/text()='v$($TaskUpdate.CandidateState.Version)'][1]/td[2]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://fastcopy.jp/help/fastcopy_cn.htm' | ConvertFrom-Html

    $ReleaseNotesNode = $Object3.SelectSingleNode("//h2[@id='history']/following-sibling::div[@class='help_section'][1]/table/tr[./td[1]/text()='v$($TaskUpdate.CandidateState.Version)'][1]/td[2]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = Invoke-WebRequest -Uri 'https://fastcopy.jp/help/fastcopy.htm' | ConvertFrom-Html

    $ReleaseNotesNode = $Object4.SelectSingleNode("//h2[@id='history']/following-sibling::div[@class='help_section'][1]/table/tr[./td[1]/text()='v$($TaskUpdate.CandidateState.Version)'][1]/td[2]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (ja-JP)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'ja-JP'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (ja-JP) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
