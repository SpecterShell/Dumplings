param($Context)

# en-US
$Object1 = Invoke-RestMethod -Uri 'https://collect.hst.com/checkUpdate' -Method Post -Body @{
  content = @{
    appkey     = '158f3069a435b314a80bdcb024f8e422'
    curversion = $Context.Status.Contains('New') ? '03.42.01.103' : $Context.LastState.Version
    lang       = 'en_us'
  } | ConvertTo-Json -Compress
}

if (-not $Object1.hasNewVersion) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.newVersion

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version -replace '(?<=^|\.)0+'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.updateUrl | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.desc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # zh-CN
    $Object2 = Invoke-RestMethod -Uri 'https://collect.hst.com/checkUpdate' -Method Post -Body @{
      content = @{
        appkey     = '158f3069a435b314a80bdcb024f8e422'
        curversion = $Context.Status.Contains('New') ? '03.42.01.103' : $Context.LastState.Version
        lang       = 'zh_cn'
      } | ConvertTo-Json -Compress
    }

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.desc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
