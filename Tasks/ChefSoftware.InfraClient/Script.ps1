param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://omnitruck.chef.io/stable/chef/metadata/?p=windows&pv=10.0.22000&v=latest&m=x86_64&prerelease=false&nightlies=false' -Headers @{
  Accept = 'application/json'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.url, '(\d+(?:\.\d+)+-\d+)').Groups[1].Value.Replace('-', '.')

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      $ReleaseNotesRaw = Invoke-RestMethod -Uri "https://packages.chef.io/release-notes/chef/$($Object1.version).md" | Convert-MarkdownToHtml | Get-TextContent
      if ($ReleaseNotesRaw -match 'Release date: ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesRaw -replace 'Release date: ([a-zA-Z]+\W+\d{1,2}\W+20\d{2})' | Format-Text
        }
      } elseif ($ReleaseNotesRaw -match '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesRaw | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesRaw | Format-Text
        }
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
