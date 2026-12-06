param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://stores1.hispace.hicloud.com/hwmarket/api/clientApi' -Method Post -Body @{
  sign        = '09001000000000w72000000000000100000000000000100101010000000250000000200b0000000001000'
  serviceType = '39'
  json        = '[{"pkgName":"AppGallery"}]'
  method      = 'client.pcupdate'
}

# Version
$Context.CurrentState.Version = $Object1.onlineApps.Where({ $_.package -eq 'AppGallery' }, 'First')[0].versionName

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.onlineApps.Where({ $_.package -eq 'AppGallery' }, 'First')[0].downurl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.onlineApps.Where({ $_.package -eq 'AppGallery' }, 'First')[0].releaseDate | ConvertFrom-UnixTimeMilliseconds

    # ReleaseNotes (zh-Hans)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-Hans'
      Key    = 'ReleaseNotes'
      Value  = $Object1.onlineApps.Where({ $_.package -eq 'AppGallery' }, 'First')[0].newFeatures | Format-Text
    }
    # ReleaseNotes (zh-Hans-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-Hans-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.onlineApps.Where({ $_.package -eq 'AppGallery' }, 'First')[0].newFeatures | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
