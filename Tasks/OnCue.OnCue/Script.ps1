param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://download.oncuetech.com/oncue/updates-stable.json').releases.Where({ $_.platform -eq 'win-x64' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrl = Join-Uri 'https://download.oncuetech.com/oncue/setup/' $Object1.filename
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = $InstallerUrl -replace '\.msi$', '.exe'
}

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      if ($Object1.releaseNotes -match 'Released ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object1.releaseNotes -replace 'Released ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})\.' | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object1.releaseNotes | Format-Text
        }
      }

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object1.infoUri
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
