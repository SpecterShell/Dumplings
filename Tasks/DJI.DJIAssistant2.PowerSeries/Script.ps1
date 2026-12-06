param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.dji.com/cn/downloads/softwares/dji-assistant-2-power-series' | Read-ResponseContent
$Object2 = $Object1 | Get-EmbeddedJson -StartsFrom '<script type="application/json" id="_SSI_DATA_downloads">' | ConvertFrom-Json -AsHashtable
$Object3 = $Object2.downloads.softwares.data | ForEach-Object { $_.softwares } | Where-Object { $_.slug -eq 'dji-assistant-2-power-series' } | Select-Object -First 1

# Version
$Context.CurrentState.Version = $Object3.windows.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object3.windows.links.Where({ $_.category -eq 'exe' }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.windows.release_at

    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object3.documents.Where({ $_.category -eq '发布记录' }, 'First')[0].url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
