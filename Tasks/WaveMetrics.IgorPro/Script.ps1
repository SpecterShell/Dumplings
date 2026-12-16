param($Context)

# en
$Object1 = Invoke-RestMethod -Uri 'https://updates.wavemetrics.com/Updaters/PHP/igor10updatecheck.php?language=en&wantBeta=0' | ConvertFrom-Ini

if ($Object1.Contains('IgorExtraInfo') -and -not $Object1.IgorExtraInfo.InfoKeys.Contains('Beta')) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Next major version available'
}

# Version
$Context.CurrentState.Version = $Object1.main.Version.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.main.InstallerPath.Trim()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.main.DisplayVersion, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://www.wavemetrics.com/news'
    }

    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    if ($ReleaseNotesUrlObject = $Object3.SelectSingleNode("//a[contains(./h2, 'Igor Pro $('{0}.{1:d2}' -f @([int[]]$TaskUpdate.CandidateState.Version.Split('.'))) Released')]")) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl $ReleaseNotesUrlObject.Attributes['href'].Value
      }

      $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4.SelectSingleNode("//span[@class='body']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

if ($TaskUpdate.ShouldSubmit -and $TaskUpdate.LastState -and $TaskUpdate.LastState.Version) {
  $ArchiveState = Copy-DumplingsTaskConfiguration $TaskUpdate.LastState
  $ArchiveState.Installer = @(
    [ordered]@{
      InstallerUrl = "https://www.wavemetrics.net/Downloads/Win/setupIgor$('{0}.{1:d2}' -f @([int[]]$TaskUpdate.LastState.Version.Split('.'))).exe"
    }
  )
  Add-DumplingsTask `
    -Name "$($Context.Name)#archive-$($TaskUpdate.LastState.Version)" `
    -Type 'PackageTask' `
    -Config $Context.Config `
    -InitialState $ArchiveState `
    -LastState $TaskUpdate.LastState `
    -DependsOn @($Context.Name) `
    -ScriptBlock {
      param($Context)
      try {
        Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true; HistoricalUpdate = $true }
      } catch {
        Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
      }
    }
}
