param($Context)

$Prefix = 'https://airsdk.wxlift.com/runtime'

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri $Prefix
  Read-PlaywrightPageContent -Page $Page
} | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.SelectSingleNode('//div[contains(@class, "miniTitle") and contains(text(), "version")]').InnerText, '(\d+(?:\.\d+){3,})').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.SelectSingleNode('//a[contains(@class, "downloadLink") and contains(@href, ".exe")]').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = (Invoke-RestMethod -Uri 'https://airsdk.wxlift.com/api/versions/release-notes').Where({ $_.versionName -eq $TaskUpdate.CandidateState.Version })

    if ($Object3) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object3[0].releasedDate | ConvertFrom-UnixTimeMilliseconds

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].releaseNotes | ForEach-Object -Process { "$($_.title): $($_.description)" } | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
