param($Context)

$Prefix = 'https://pan.tencent.com/api/upgrade/'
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
    # ReleaseNotes (en-US)
    $ReleaseNotes = [System.Text.StringBuilder]::new()
    if ($Object1.Contains('features') -and $Object1.features.Contains('en-US')) {
      $ReleaseNotes = $ReleaseNotes.AppendLine('功能更新：')
      $ReleaseNotes = $ReleaseNotes.AppendLine(($Object1.features.'en-US' | ConvertTo-UnorderedList))
    }
    if ($Object1.Contains('bugfixs') -and $Object1.bugfixs.Contains('en-US')) {
      $ReleaseNotes = $ReleaseNotes.AppendLine('功能修复：')
      $ReleaseNotes = $ReleaseNotes.AppendLine(($Object1.bugfixs.'en-US' | ConvertTo-UnorderedList))
    }
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes.ToString() | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotes (zh-CN)
    $ReleaseNotesCN = [System.Text.StringBuilder]::new()
    if ($Object1.Contains('features') -and $Object1.features.Contains('zh-CN')) {
      $ReleaseNotesCN = $ReleaseNotesCN.AppendLine('功能更新：')
      $ReleaseNotesCN = $ReleaseNotesCN.AppendLine(($Object1.features.'zh-CN' | ConvertTo-UnorderedList))
    }
    if ($Object1.Contains('bugfixs') -and $Object1.bugfixs.Contains('zh-CN')) {
      $ReleaseNotesCN = $ReleaseNotesCN.AppendLine('功能修复：')
      $ReleaseNotesCN = $ReleaseNotesCN.AppendLine(($Object1.bugfixs.'zh-CN' | ConvertTo-UnorderedList))
    }
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN.ToString() | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
