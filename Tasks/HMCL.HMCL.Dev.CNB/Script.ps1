param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://api.cnb.cool/HMCL-dev/HMCL/-/releases' -Headers @{ Accept = 'application/vnd.cnb.api+json'; Authorization = $Global:DumplingsSecret.CNBToken }).Where({ $_.prerelease -eq $true -and $_.tag_name -match '^v?\d+\.\d+\.0\.\d+$' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') }, 'First')[0].brower_download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://docs.hmcl.net/changelog/dev.html#HMCL-$($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/HMCL-dev/HMCL-docs/HEAD/_changelogs/dev/$($Context.CurrentState.Version.Split('.')[0..1] -join '.')/$($Context.CurrentState.Version).md" | Convert-MarkdownToHtml

    # Remove the "详细版本介绍" link
    $Object2.SelectNodes('//a[contains(text(), "详细版本介绍")]').ForEach({ $_.Remove() })

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2 | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
