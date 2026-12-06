param($Context)

$Prefix = 'https://dl.ifile.space/update/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri 'https://ifile.space/update' -Method Post -Body (
      @{
        action = 'desktop'
      } | ConvertTo-Json -Compress
    ) -ContentType 'application/json; charset=utf-8'
    $Object3 = $Object2.data.list.Where({ $_.title -eq $Context.CurrentState.Version }, 'First')

    if ($Object3) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime ??= [datetime]::ParseExact($Object3[0].addtime.ToString(), 'yyyyMMdd', $null).ToString('yyyy-MM-dd')

      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].contentfmt | ForEach-Object -Process {
          $TypeName = switch ($_.Type) {
            'youhua' { '优化' }
            'xiufu' { '修复' }
            'xinzeng' { '新增' }
            Default { $_ }
          }
          "【${TypeName}】$($_.content)"
        } | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
