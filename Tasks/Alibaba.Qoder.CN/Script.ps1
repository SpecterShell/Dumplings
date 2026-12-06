param($Context)

$Prefix = 'https://static.qoder.com.cn/qoder-app/releases/'
# User
$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml
# Machine
$Object2 = Invoke-RestMethod -Uri "${Prefix}latest-system.yml" | ConvertFrom-Yaml

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: user: $($Object1.version), machine: $($Object2.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'user'
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'machine'
  InstallerUrl = Join-Uri $Prefix $Object2.files[0].url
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
    $Object2 = Invoke-WebRequest -Uri 'https://docs.qoder.cn/product-overview/qoder-update-log' | ConvertFrom-Html

    $ReleaseNotesCNTitleNode = $Object2.SelectSingleNode("//div[@data-component-part='update-description' and contains(., 'Qoder $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesCNTitleNode) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNTitleNode.SelectSingleNode("ancestor::div[contains(@class, 'update')][1]//div[@data-component-part='update-content']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
