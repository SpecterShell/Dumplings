param($Context)

$Prefix = 'https://coderbag.com/product/quickcpu'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Latest Version:\s*(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.outerHTML -match 'Download Quick CPU Free' } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.Content, 'Released:\s*(\d{1,2}\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotes (en-US)
    $Object2 = Invoke-WebRequest -Uri 'https://coderbag.com/product/quickcpu/release-notes' | ConvertFrom-Html
    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[contains(@class, 'group-box') and contains(./div[contains(@class, 'header')], '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./div[contains(@class, "content")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

if ($TaskUpdate.ShouldSubmit -and $TaskUpdate.LastState -and $TaskUpdate.LastState.Version) {
  # Old version auto-update. The publisher serves the current release from the
  # versionless 'currentversion' URL and publishes a versioned URL under
  # 'release/<version>/' only after a newer version becomes current. Re-point
  # the previous version's manifest to its versioned release URL so it keeps
  # serving the correct installer. IgnorePRCheck is required because that
  # version's pull request was already opened by the first submit above.
  $ArchiveState = Copy-DumplingsTaskConfiguration $TaskUpdate.LastState
  $ArchiveState.Installer = @(
    [ordered]@{
      Architecture = 'x64'
      InstallerUrl = "https://coderbag.com/assets/downloads/cpm/release/$($TaskUpdate.LastState.Version)/QuickCpuSetup-$($TaskUpdate.LastState.Version).msi"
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
