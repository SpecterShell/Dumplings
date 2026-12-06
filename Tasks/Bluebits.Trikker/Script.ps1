param($Context)

$InstallerUrl = Get-RedirectedUrl -Uri 'https://www.trikker.be/en/web-version-windows'

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType        = 'zip'
  NestedInstallerType  = 'msi'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "Trikker_V$($Context.CurrentState.Version).msi" })
  InstallerUrl         = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    try {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://www.trikker.be/blog/news-2'
      }

      $Object2 = Invoke-RestMethod -Uri 'https://www.trikker.be/en/blog/news-2/feed'
      $Object3 = $Object2.Where({ $_.title.Contains($Context.CurrentState.Version) }, 'First')

      if ($Object3) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $Object3[0].updated | Get-Date -AsUTC

        # ReleaseNotesUrl (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $ReleaseNotesUrl = $Object3[0].link.href.Replace('/en/', '/')
        }

        $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object4.SelectSingleNode('//div[contains(@class, "o_wblog_post_content_field")]') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
