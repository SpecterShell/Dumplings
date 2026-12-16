param($Context)

$ReleaseNotesUrl = 'https://www.thunderheadeng.com/docs/latest/pathfinder/'
$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent $ReleaseNotesUrl | Join-String -Separator "`n"
$ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl ([regex]::Match($Object1, 'var t="([^"]+)"').Groups[1].Value)
$Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent $ReleaseNotesUrl | Join-String -Separator "`n"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [regex]::Match($Object2, '"(https://www.thunderheadeng.net/releases/Pathfinder-[^"]+?\.msi)"').Groups[1].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:-\d+)+)').Groups[1].Value.Replace('-', '.') -replace '^20'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl
      }

      $Object3 = $Object2 | ConvertFrom-Html
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3.SelectSingleNode('//main') | Get-TextContent | Format-Text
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
    $SubmissionOptions = [ordered]@{}
    if ("20$($Context.CurrentState.Version.Split('.')[0])" -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '20\d{2}', "20$($Context.CurrentState.Version.Split('.')[0])"
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'PackageName'
        Value  = { $_ -replace '20\d{2}', "20$($Context.CurrentState.Version.Split('.')[0])" }
      }
    }
    Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
  }
}
