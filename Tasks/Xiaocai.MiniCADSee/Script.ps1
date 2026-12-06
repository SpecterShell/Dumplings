param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://aec.pcw365.com/forceupdatenew.php?type=view&bit=0'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://aec.pcw365.com/forceupdatenew.php?type=view&bit=1'

# Version
$Context.CurrentState.Version = $Object2.root.curversionnow_name

if ($Object1.root.curversionnow_name -ne $Object2.root.curversionnow_name) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.root.curversionnow_name)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.root.curversionnow_name)"
  throw 'Inconsistent versions detected'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.root.updateExeUrl | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.root.updateExeUrl | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.root.description.'#text' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
