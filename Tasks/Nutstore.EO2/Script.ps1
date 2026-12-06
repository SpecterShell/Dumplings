param($Context)

$Response = Invoke-RestMethod -Uri 'https://pkg-cdn.jianguoyun.com/static/exe/latestVersion'
# x86
$Object1 = $Response.Where({ $_.OS -eq 'yiyang-suite-win-x86' }, 'First')[0]
# x64
$Object2 = $Response.Where({ $_.OS -eq 'yiyang-suite-win-x64' }, 'First')[0]
# arm64
$Object3 = $Response.Where({ $_.OS -eq 'yiyang-suite-win-arm64' }, 'First')[0]

if ((@($Object1, $Object2, $Object3) | Sort-Object -Property 'exVer' -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.exVer)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.exVer)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object3.exVer)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.exVer

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.exUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.exUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object3.exUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object4 = Invoke-WebRequest -Uri 'https://www.eo2suite.cn/update/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object4.SelectSingleNode("//div[@class='container']/div[@class='row' and contains(./div[1], 'v $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match(
        $ReleaseNotesNode.SelectSingleNode('./div[1]').InnerText,
        '(\d{4}\.\d{1,2}\.\d{1,2})'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./div[2]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
