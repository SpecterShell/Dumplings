param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://builds.balsamiq.com/bwd/win.jsonp' | Get-EmbeddedJson -StartsFrom 'jsoncallback(' | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = "https://build_archives.s3.amazonaws.com/Wireframes-Windows/Balsamiq_Wireframes_$($Context.CurrentState.Version)_x86_Setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "https://build_archives.s3.amazonaws.com/Wireframes-Windows/Balsamiq_Wireframes_$($Context.CurrentState.Version)_x64_Setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.date | Get-Date -Format 'yyyy-MM-dd'
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Object2 = Invoke-WebRequest -Uri 'https://balsamiq.com/wireframes/desktop/release-notes/#win' | ConvertFrom-Html
      $ReleaseNotesNode = $Object2.SelectSingleNode("//*[@class='whats-new-entry' and contains(., 'Windows: $($Context.CurrentState.Version)')]")

      if ($ReleaseNotesNode) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime ??= [regex]::Match($ReleaseNotesNode.InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNode.SelectNodes('.//hr[1]/following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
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

    if ($Context.Status.Contains('New') -and ($Context.LastState.Version.Split('.')[0..1] -join '.') -ne ($Context.CurrentState.Version.Split('.')[0..1] -join '.')) {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Major or minor version number has changed, please update the old installer URLs.'
    }
  }
}
