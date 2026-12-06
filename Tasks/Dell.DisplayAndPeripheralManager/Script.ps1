param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.dell.com/support/driver/en-us/dep/api/driverlist/packdriversbyproduct?productcode=dell-display-peripheral-manager&oscode=WT64A&lob=Software' -Headers @{
  'Accept'           = '*/*'
  'X-Requested-With' = 'XMLHttpRequest'
}
$Shift = -3
$Object2 = $Object1.Content.ToCharArray() | ForEach-Object -Process {
  if ($_ -ge 'A' -and $_ -le 'Z') {
    [char](($_ - 65 + $Shift + 26) % 26 + 65)
  } elseif ($_ -ge 'a' -and $_ -le 'z') {
    [char](($_ - 97 + $Shift + 26) % 26 + 97)
  } else {
    [char]$_
  }
} | Join-String -Separator '' | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.DriverListData[0].FileFrmtInfo.HttpFileLocation -replace '^https://dl\.dell\.com/', 'https://downloads.dell.com/'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.DriverListData[0].ReleaseDateValue.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
