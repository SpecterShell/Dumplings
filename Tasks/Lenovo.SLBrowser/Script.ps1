param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://hao.lenovo.com.cn/browser-service-api/release' -Method Post -Body (
  @{
    browserActive  = 0
    browserChannel = '10'
    browserVersion = $Context.Status.Contains('New') ? '9.0.3.1311' : $Context.LastState.Version
    osBits         = '64'
    sn             = '0'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

if ($Object1.code -eq '40001') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = Invoke-RestMethod -Uri "$($Object1.data.releaseUrl)SLBUpdate.ini" | ConvertFrom-Ini
$Object3 = $Object2.files.GetEnumerator().Where({ $_.Value.Split('#')[2].Contains('\installer\') }, 'First')[0].Value.Split('#')

# Version
$Context.CurrentState.Version = $Object3[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = "$($Object1.data.releaseUrl)RootPath/SLBInstall/$($Object3[1])/$($Object3[0]).zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $Object3[0]
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.description | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
