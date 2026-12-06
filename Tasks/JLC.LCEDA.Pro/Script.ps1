param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://lceda.cn/page/download' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl = Join-Uri 'https://image.lceda.cn/' $Object1.SelectSingleNode('//a[contains(@data-url, ".exe") and contains(@data-url, "x64") and contains(@data-url, "pro")]').Attributes['data-url'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $InstallerUrl.Replace('-x64-', '-arm64-')
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '-(\d+\.\d+\.\d+(?:\.\d+)*)[-.]').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://pro.lceda.cn/page/update-record' | ConvertFrom-Html
    $Object3 = [System.IO.StringReader]::new(($Object2.SelectSingleNode('//*[contains(@class, "doc-body-left")]') | Get-TextContent))

    while ($Object3.Peek() -ne -1) {
      $String = $Object3.ReadLine()
      if ($String -match "^v?$([regex]::Escape($Context.CurrentState.Version))") {
        break
      }
    }
    if ($Object3.Peek() -ne -1) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while ($Object3.Peek() -ne -1) {
        $String = $Object3.ReadLine()
        if ($String -match '^(20\d{2}\.\d{1,2}\.\d{1,2})') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } elseif ($String -notmatch '^v?(\d+(?:\.\d+)+)') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }

    $Object3.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
