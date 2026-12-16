param($Context)

function Get-ReleaseNotes {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/itchio/itch/releases"
    }

    $Object3 = Invoke-GitHubApi -Uri "https://api.github.com/repos/itchio/itch/releases/tags/v$($Context.CurrentState.Version)"

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object3.body)) {
      $ReleaseNotesObject = $Object3.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object3.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = Invoke-RestMethod -Uri 'https://broth.itch.zone/itch/windows-amd64/versions'

# Version
$Context.CurrentState.Version = $Object1.versions[0]

$Object2 = Invoke-RestMethod -Uri 'https://broth.itch.zone/install-itch/windows-amd64/versions'

# InstallerVersion
$Context.CurrentState.InstallerVersion = $Object2.versions[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://broth.itch.zone/install-itch/windows-amd64/$($Context.CurrentState.InstallerVersion)/archive/default"
}

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The version has changed
$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'Updated|Rollbacked' {
    Get-ReleaseNotes

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
    return
  }
}

# Case 3: The installer version has changed
if ($Context.LastState.InstallerVersion -ne $Context.CurrentState.InstallerVersion) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The installer version has changed'

  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 4: The version and the installer version have not changed
Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
