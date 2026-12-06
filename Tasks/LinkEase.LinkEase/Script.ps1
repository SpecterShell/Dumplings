param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.linkease.com/downloads/client-version/'

# Version
$Context.CurrentState.Version = $Object1.versions.Where({ $_.prop -eq 'Win' }, 'First')[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://fw.koolcenter.com/binary/LinkEase/Client/LinkEaseSetupWin32.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://fw.koolcenter.com/binary/LinkEase/Client/LinkEaseSetup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }

    $ReleaseNotesUrl = "https://doc.linkease.com/zh/guide/linkease/changelog/$($Context.CurrentState.Version).html"

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    # Remove link buttons
    $Object2.SelectNodes('//span[@class="sr-only"]').ForEach({ $_.Remove() })
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectNodes('//main/div[contains(@class, "content__default")]/h3[1]/following-sibling::node()') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
