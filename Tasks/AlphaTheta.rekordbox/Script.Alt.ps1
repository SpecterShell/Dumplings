param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://rekordbox.com/hidden2/rb7_release/apl/check_updater.php' -Method Post -Body @{
  UP_NAME    = 'rekordbox4'
  OS_TYPE    = 'Windows'
  OS_VERSION = '10-64-64'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, 'UP_VER=([^;]+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = [regex]::Match($Object1, 'UP_URL=([^;]+)').Groups[1].Value
}

# RealVersion
$Context.CurrentState.RealVersion = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'x64_(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      $Object2 = Invoke-WebRequest -Uri 'https://rekordbox.com/support/releasenote/' | ConvertFrom-Html

      $ReleaseNotesNode = $Object2.SelectSingleNode("//li[contains(@class, 'rb-g-list-item') and contains(./h2, '$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesNode) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNode.SelectSingleNode('./*[contains(@id, "content")]') | Get-TextContent | Format-Text
        }

        # ReleaseTime
        if ($ReleaseNotesNode.SelectSingleNode('./h2') -and [regex]::Match($ReleaseNotesNode.SelectSingleNode('./h2').InnerText, '(20\d{2}\W+\d{1,2}\W+\d{1,2})').Groups[1].Value) {
          $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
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
