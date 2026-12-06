param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://www.wmvideo.com/client/api/updatecheck?digit=32&os=Windows%2010'

# x64
$Object2 = Invoke-RestMethod -Uri 'https://www.wmvideo.com/client/api/updatecheck?digit=64&os=Windows%2010'

if ($Object1.CurrentVersionNumber -ne $Object2.CurrentVersionNumber) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.CurrentVersionNumber)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.CurrentVersionNumber)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.CurrentVersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.FileURL | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.FileURL | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-RestMethod -Uri 'https://www.wmvideo.com/download/update_history?page=1&pagesize=5'

    $ReleaseNotesObject = $Object3.data.Where({ $_.version -eq $Context.CurrentState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesObject[0].date | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotes = [System.Text.StringBuilder]::new()
      if ($ReleaseNotesObject[0].new) {
        $ReleaseNotes = $ReleaseNotes.AppendLine('新增')
        $ReleaseNotes = $ReleaseNotes.AppendLine(($ReleaseNotesObject.new.Split('##') | ConvertTo-OrderedList))
      }
      if ($ReleaseNotesObject[0].fix) {
        $ReleaseNotes = $ReleaseNotes.AppendLine('修复')
        $ReleaseNotes = $ReleaseNotes.AppendLine(($ReleaseNotesObject.fix.Split('##') | ConvertTo-OrderedList))
      }
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes.ToString() | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
