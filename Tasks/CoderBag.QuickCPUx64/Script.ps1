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
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($Object1.Content, 'Released:\s*(\d{1,2}\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      # ReleaseNotes (en-US)
      $Object2 = Invoke-WebRequest -Uri 'https://coderbag.com/product/quickcpu/release-notes' | ConvertFrom-Html
      $ReleaseNotesNode = $Object2.SelectSingleNode("//div[contains(@class, 'group-box') and contains(./div[contains(@class, 'header')], '$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesNode) {
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNode.SelectSingleNode('./div[contains(@class, "content")]') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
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

    if (-not $Context.Status.Contains('New')) {
      # Old version auto-update. The publisher serves the current release from the
      # versionless 'currentversion' URL and publishes a versioned URL under
      # 'release/<version>/' only after a newer version becomes current. Re-point
      # the previous version's manifest to its versioned release URL so it keeps
      # serving the correct installer. IgnorePRCheck is required because that
      # version's pull request was already opened by the first submit above.
      $Context.CurrentState = $Context.LastState
      $Context.CurrentState.Installer = @(
        [ordered]@{
          Architecture = 'x64'
          InstallerUrl = "https://coderbag.com/assets/downloads/cpm/release/$($Context.CurrentState.Version)/QuickCpuSetup-$($Context.CurrentState.Version).msi"
        }
      )
      Reset-DumplingsTaskMessage -Context $Context
      $Context.Config.IgnorePRCheck = $true
      try {
        Submit-DumplingsTaskManifest -Context $Context
      } catch {
        Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
      }
    }
  }
}
