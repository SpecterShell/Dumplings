param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.thunderheadeng.net/version.json'
$Entry = @($Object1.pathfinder)[0]
$Revision = ([string]$Entry.revision).Trim()
if (-not $Revision) {
  throw 'Pathfinder revision not found in version.json'
}

# Version
$Context.CurrentState.Version = $Revision -replace '^20'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://www.thunderheadeng.net/releases/Pathfinder-$($Revision.Replace('.', '-'))-x64-en.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # PackageName (en-US)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'PackageName'
    Value  = "Pathfinder 20$($Context.CurrentState.Version.Split('.')[0])"
  }

  try {
    $ReleaseNotesUrl = if ($Entry.address) { [string]$Entry.address } else { 'https://www.thunderheadeng.com/docs/latest/pathfinder/' }
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $MainNode = $Object2.SelectSingleNode('//main')
    if ($MainNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $MainNode | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$SubmissionOptions = [ordered]@{}
if ("20$($Context.CurrentState.Version.Split('.')[0])" -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
  $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '20\d{2}', "20$($Context.CurrentState.Version.Split('.')[0])"
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState -SubmissionOptions $SubmissionOptions
