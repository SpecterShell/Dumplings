param($Context)

$Response = Invoke-RestMethod -Uri 'https://www.jianguoyun.com/static/exe/latestVersion'
# x86 + x64
$Object1 = $Response.Where({ $_.OS -eq 'win-wpf-client-v2' }, 'First')[0]
# arm64
$Object2 = $Response.Where({ $_.OS -eq 'win-wpf-client-arm64-v2' }, 'First')[0]

if ($Object1.exVer -ne $Object2.exVer) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 + x64 version: $($Object1.exVer)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.exVer)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.exVer

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://pkg-cdn.jianguoyun.com/static/exe/installer/$($Context.CurrentState.Version)/NutstoreWindowsWPF_Full_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://pkg-cdn.jianguoyun.com/static/exe/installer/$($Context.CurrentState.Version)/NutstoreWindowsWPF_Full_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://pkg-cdn.jianguoyun.com/static/exe/installer/$($Context.CurrentState.Version)/NutstoreWindowsWPF_Full_$($Context.CurrentState.Version)_ARM64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://help.jianguoyun.com/?p=1415' | ConvertFrom-Html

    $ReleaseNotesNode = $Object3.SelectSingleNode("//*[@id='post-1415']/div/p[contains(./strong/text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match(
        $ReleaseNotesNode.SelectSingleNode('./strong').InnerText,
        '(\d{4}年\d{1,2}月\d{1,2}日)'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./following-sibling::ol[1]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
