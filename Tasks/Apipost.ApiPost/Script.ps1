param($Context)

$Headers = @{
  'Content-Type'     = 'application/json'
  'apipost-machine'  = '0'
  'apipost-platform' = 'Win'
  'apipost-terminal' = 'client'
  'apipost-version'  = $Context.Status.Contains('New') ? '8.1.17' : $Context.LastState.Version
}
# x86
$Object1 = (Invoke-WebRequest -Uri 'https://workspace.apipost.net/api/upgrade/check_update' -Method Post -Headers $Headers -Body '{"arch":"ia32"}' -ContentType 'application/json').Content | ConvertFrom-Json -AsHashtable
if ($Object1.data.Count -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version (x86) $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# x64
$Object2 = (Invoke-WebRequest -Uri 'https://workspace.apipost.net/api/upgrade/check_update' -Method Post -Headers $Headers -Body '{"arch":"x64"}' -ContentType 'application/json').Content | ConvertFrom-Json -AsHashtable
if ($Object2.data.Count -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version (x64) $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

if ($Object1.data.version.latest_version -ne $Object2.data.version.latest_version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.data.version.latest_version), x64: $($Object2.data.version.latest_version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.data.version.latest_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.data.version.download_url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.data.version.download_url
}

switch -Regex (Get-DumplingsTaskStatus -Context $Context) {
  'New|Changed|Updated' {
    try {
      if ($Object1.data.version.short_desc -match '(20\d{2}-\d{1,2}-\d{1,2})') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($Object1.data.version.short_desc -split '20\d{2}-\d{1,2}-\d{1,2}')[1] | Format-Text
        }
      } else {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object1.data.version.short_desc | Format-Text
        }

        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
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
