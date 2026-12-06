param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrlX86 = Get-RedirectedUrl -Uri 'https://www.ticktick.com/static/getApp/download?type=win'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = Get-RedirectedUrl -Uri 'https://www.ticktick.com/static/getApp/download?type=win64'
}

$VersionX86 = [regex]::Match($InstallerUrlX86, '_(\d{4})[_.]').Groups[1].Value -creplace '(?<=\d)(\d)', '.$1'
$VersionX64 = [regex]::Match($InstallerUrlX64, '_(\d{4})[_.]').Groups[1].Value -creplace '(?<=\d)(\d)', '.$1'

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: ${VersionX86}, x64: ${VersionX64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Global:DumplingsStorage.Contains('TickTick') -and $Global:DumplingsStorage.TickTick.Contains($Context.CurrentState.Version)) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Global:DumplingsStorage.TickTick[$Context.CurrentState.Version].ReleaseTime | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage.TickTick[$Context.CurrentState.Version].ReleaseNotes
      }
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage.TickTick[$Context.CurrentState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
