param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://multicommander.com/updates/version.xml'
$Object2 = $Object1.SelectSingleNode('/updates/multicommander[1]/stable')

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object2.full.Where({ $_.platform -eq '32bit' }, 'First')[0].url | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.full.Where({ $_.platform -eq '64bit' }, 'First')[0].url | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri "https://multicommander.com/ReleaseInfo/$($Context.CurrentState.Version.Split('.')[-1])" | ConvertFrom-Html

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://multicommander.com/ReleaseInfo/$($Context.CurrentState.Version.Split('.')[-1])"
    }

    $ReleaseTime = [datetime]::new(0)
    if ([datetime]::TryParse($Object3.SelectSingleNode('//*[@class="release-date"]').InnerText, (Get-Culture 'nl-NL'), [ref]$ReleaseTime) -or [datetime]::TryParse($Object3.SelectSingleNode('//*[@class="release-date"]').InnerText, [ref]$ReleaseTime)) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseTime.ToString('yyyy-MM-dd')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectSingleNode('//*[contains(@class, "release-info")]/div[1]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
