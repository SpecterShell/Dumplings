param($Context)

$Prefix = 'https://download.documentfoundation.org/libreoffice/stable/'

$Object1 = Invoke-WebRequest -Uri 'https://www.libreoffice.org/download/' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = $Object1.SelectNodes('//*[@class="version_heading"]').InnerText | ForEach-Object -Process { $_.Trim() } | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/win/x86/LibreOffice_$($Context.CurrentState.Version)_Win_x86.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/win/x86_64/LibreOffice_$($Context.CurrentState.Version)_Win_x86-64.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/win/aarch64/LibreOffice_$($Context.CurrentState.Version)_Win_aarch64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  # ReleaseNotesUrl
  # $TaskUpdate.CandidateState.Locale += [ordered]@{
  #   Key   = 'ReleaseNotesUrl'
  #   Value = 'https://wiki.documentfoundation.org/ReleaseNotes'
  # }

  try {
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Key   = 'ReleaseNotesUrl'
    #   Value = $ReleaseNotesUrl = Get-RedirectedUrl -Uri "https://hub.libreoffice.org/ReleaseNotes/?LOvers=$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.')&LOlocale=en-US"
    # }

    # The release notes part has been disabled, as it always has a length over 10000 characters
    # if ($ReleaseNotesUrl.Contains(($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.'))) {
    #   $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    #   # Remove images and footnotes
    #   $Object2.SelectNodes('.//*[contains(@class, "gallery")]').ForEach({ $_.Remove() })
    #   # ReleaseNotes (en-US)
    #   $TaskUpdate.CandidateState.Locale += [ordered]@{
    #     Locale = 'en-US'
    #     Key    = 'ReleaseNotes'
    #     Value  = $Object2.SelectNodes('//*[name()="mw:tocplace"]/following-sibling::*') | Get-TextContent | Format-Text
    #   }
    # } else {
    #   Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl
  # $TaskUpdate.CandidateState.Locale += [ordered]@{
  #   Locale = 'zh-CN'
  #   Key    = 'ReleaseNotesUrl'
  #   Value  = 'https://wiki.documentfoundation.org/ReleaseNotes'
  # }

  try {
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Locale = 'zh-CN'
    #   Key    = 'ReleaseNotesUrl'
    #   Value  = $ReleaseNotesUrlCN = Get-RedirectedUrl -Uri "https://hub.libreoffice.org/ReleaseNotes/?LOvers=$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.')&LOlocale=zh-CN"
    # }

    # if ($ReleaseNotesUrlCN.Contains(($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.'))) {
    #   $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrlCN | ConvertFrom-Html

    #   # Remove images and footnotes
    #   $Object3.SelectNodes('.//*[contains(@class, "gallery")]').ForEach({ $_.Remove() })
    #   # ReleaseNotes (zh-CN)
    #   $TaskUpdate.CandidateState.Locale += [ordered]@{
    #     Locale = 'zh-CN'
    #     Key    = 'ReleaseNotes'
    #     Value  = $Object3.SelectNodes('//*[name()="mw:tocplace"]/following-sibling::*') | Get-TextContent | Format-Text
    #   }
    # } else {
    #   Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

if ($TaskUpdate.ShouldSubmit -and $TaskUpdate.LastState -and $TaskUpdate.LastState.Version) {
  $ArchiveState = Copy-DumplingsTaskConfiguration $TaskUpdate.LastState

  $Prefix2 = 'https://downloadarchive.documentfoundation.org/libreoffice/old/'
  $ArchiveState.Installer = @(
    [ordered]@{
      Architecture = 'x86'
      InstallerUrl = "${Prefix2}$($TaskUpdate.LastState.RealVersion)/win/x86/LibreOffice_$($TaskUpdate.LastState.RealVersion)_Win_x86.msi"
    }
    [ordered]@{
      Architecture = 'x64'
      InstallerUrl = "${Prefix2}$($TaskUpdate.LastState.RealVersion)/win/x86_64/LibreOffice_$($TaskUpdate.LastState.RealVersion)_Win_x86-64.msi"
    }
    [ordered]@{
      Architecture = 'arm64'
      InstallerUrl = "${Prefix2}$($TaskUpdate.LastState.RealVersion)/win/aarch64/LibreOffice_$($TaskUpdate.LastState.RealVersion)_Win_aarch64.msi"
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
