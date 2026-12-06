param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ifile.space/download' -Method Post -Body '{}' -ContentType 'application/json; charset=utf-8'

# Version
$Context.CurrentState.Version = $Object1.data.serverbanben.title

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://dl.ifile.space/apps/ifile_windows_amd64_$($Context.CurrentState.Version).zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-RestMethod -Uri 'https://ifile.space/update' -Method Post -Body (
      @{
        action = 'serve'
      } | ConvertTo-Json -Compress
    ) -ContentType 'application/json; charset=utf-8'
    $Object3 = $Object2.data.list.Where({ $_.title -eq $Context.CurrentState.Version }, 'First')

    if ($Object3) {
      if ($Object3[0].addtime -match '^(\d{8})$') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object3[0].addtime.ToString(), 'yyyyMMdd', $null).ToString('yyyy-MM-dd')
      } elseif ($Object3[0].addtime -match '^\d+$') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $Object3[0].addtime | ConvertFrom-UnixTimeSeconds
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
      }

      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].contentfmt | ForEach-Object -Process {
          $TypeName = switch ($_.Type) {
            'youhua' { '优化' }
            'xiufu' { '修复' }
            'xinzeng' { '新增' }
            default { $_ }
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
