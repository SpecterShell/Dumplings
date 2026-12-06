param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dbeaver.com/product/dbeaver-ee-version.xml'

# Version
$Context.CurrentState.Version = $Object1.version.number

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = "https://downloads.dbeaver.net/enterprise/$($Context.CurrentState.Version)/dbeaver-ee-$($Context.CurrentState.Version)-windows-x86_64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = "https://downloads.dbeaver.net/enterprise/$($Context.CurrentState.Version)/dbeaver-ee-$($Context.CurrentState.Version)-windows-x86_64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'user'
  InstallerUrl = "https://downloads.dbeaver.net/enterprise/$($Context.CurrentState.Version)/dbeaver-ee-$($Context.CurrentState.Version)-windows-aarch64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'machine'
  InstallerUrl = "https://downloads.dbeaver.net/enterprise/$($Context.CurrentState.Version)/dbeaver-ee-$($Context.CurrentState.Version)-windows-aarch64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.version.date, 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.version.'release-notes'.'#cdata-section' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
