param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.jisupdfeditor.com/' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('//*[@id="banner"]/div/div[2]/ul/li[1]').InnerText,
  'V([\d\.]+)'
).Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = [regex]::Match($Context.CurrentState.Version, '(\d+\.\d+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//*[@id="banner"]/div/div[2]/a').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match(
      $Object1.SelectSingleNode('//*[@id="banner"]/div/div[2]/ul/li[2]').InnerText,
      '(\d{4}-\d{1,2}-\d{1,2})'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
