param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://nativesoft.com/api/releases.check' -Method Post -Body (
  @{
    product      = 'NativeRest'
    version      = $Context.Status.Contains('New') ? '2.1.7' : $Context.LastState.Version
    platform     = 'Windows'
    architecture = 'Intel'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://nativesoft.com/changelog' | ConvertFrom-Html

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match(
      $Object2.SelectSingleNode("//h2[@id='release$($Context.CurrentState.Version.Replace('.', ''))header']").InnerText,
      '([a-zA-Z]+\W+\d{1,2}\W+\d{4})'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectSingleNode("//*[@id='release$($Context.CurrentState.Version.Replace('.', ''))features']") | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
