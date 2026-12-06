param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dl.lazycatmicroserver.com/client/desktop/lzc-client-desktop.exe.metadata.json'

if ([string]::IsNullOrWhiteSpace($Object1.buildVersion)) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'The feed returned an invalid response'
  return
}

# Version
$Context.CurrentState.Version = $Object1.buildVersion -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://dl.lazycatmicroserver.com/client/desktop/stable/lzc-client-desktop_$($Object1.buildVersion).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $ReleaseNotesNode = $Object1.changelogs.Where({ $_.language -eq 'zh' }, 'First')
    if ($ReleaseNotesNode.changelog) {
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.changelog -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ConvertTo-UnorderedList | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotes (en-US)
    $ReleaseNotesNode = $Object1.changelogs.Where({ $_.language -eq 'en' }, 'First')
    if ($ReleaseNotesNode.changelog) {
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.changelog -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ConvertTo-UnorderedList | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
