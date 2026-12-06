param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.isobuster.com/isobuster/onlinecheck.php' -UserAgent 'Mozilla/5.0 (compatible; IsoBuster)'
$Object2 = ([regex]::Match($Object1.Content, '(?s)<!--(.+?)-->').Groups[1].Value | ConvertFrom-Ini).'IsoBuster Online Query Response Data'

# Version
$Context.CurrentState.Version = $Object2.BUILD

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.isobuster.com/downloads/isobuster/isobuster_install.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.isobuster.com/downloads/isobuster/isobuster_install_64bit.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = Get-Date -Year $Object2.BUILD_DATE_YEAR -Month $Object2.BUILD_DATE_MONTH -Day $Object2.BUILD_DATE_DAY -Format 'yyyy-MM-dd'
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

    try {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://www.isobuster.com/news/'
      }

      $Object3 = (Invoke-RestMethod -Uri 'https://www.isobuster.com/feeds/news.xml').Where({ $_.title.Contains($Context.CurrentState.RealVersion) }, 'First')

      if ($Object3) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime ??= $Object3[0].pubDate | Get-Date -AsUTC

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object3[0].description | Format-Text
        }

        # ReleaseNotesUrl
        $Context.CurrentState.Locale += [ordered]@{
          Key   = 'ReleaseNotesUrl'
          Value = $Object3[0].link
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated|Rollbacked' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated|Rollbacked' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
