param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://qemu.weilnetz.de/?F=0'
$Object2 = [regex]::Match($Object1.Content, '<strong>(?<Date>\d{4}-\d{1,2}-\d{1,2})</strong>: New QEMU installer \((?<Version>\d+(?:\.\d+)+)\)')
$Object3 = $Object2.Groups['Date'].Value | Get-Date

# Version
$Context.CurrentState.Version = $Object2.Groups['Version'].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://qemu.weilnetz.de/w64/$($Object3.ToString('yyyy'))/qemu-w64-setup-$($Object3.ToString('yyyyMMdd')).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://qemu.weilnetz.de/aarch64/$($Object3.ToString('yyyy'))/qemu-arm-setup-$($Object3.ToString('yyyyMMdd')).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.ToString('yyyy-MM-dd')

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://wiki.qemu.org/ChangeLog/$($Context.CurrentState.Version.Split('.')[0..1] -join '.')"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
