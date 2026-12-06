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
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

    # ReleaseNotesUrl
    # $Context.CurrentState.Locale += [ordered]@{
    #   Key   = 'ReleaseNotesUrl'
    #   Value = 'https://wiki.documentfoundation.org/ReleaseNotes'
    # }

    try {
      # $Context.CurrentState.Locale += [ordered]@{
      #   Key   = 'ReleaseNotesUrl'
      #   Value = $ReleaseNotesUrl = Get-RedirectedUrl -Uri "https://hub.libreoffice.org/ReleaseNotes/?LOvers=$($Context.CurrentState.Version.Split('.')[0..1] -join '.')&LOlocale=en-US"
      # }

      # The release notes part has been disabled, as it always has a length over 10000 characters
      # if ($ReleaseNotesUrl.Contains(($Context.CurrentState.Version.Split('.')[0..1] -join '.'))) {
      #   $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      #   # Remove images and footnotes
      #   $Object2.SelectNodes('.//*[contains(@class, "gallery")]').ForEach({ $_.Remove() })
      #   # ReleaseNotes (en-US)
      #   $Context.CurrentState.Locale += [ordered]@{
      #     Locale = 'en-US'
      #     Key    = 'ReleaseNotes'
      #     Value  = $Object2.SelectNodes('//*[name()="mw:tocplace"]/following-sibling::*') | Get-TextContent | Format-Text
      #   }
      # } else {
      #   Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      # }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    # ReleaseNotesUrl
    # $Context.CurrentState.Locale += [ordered]@{
    #   Locale = 'zh-CN'
    #   Key    = 'ReleaseNotesUrl'
    #   Value  = 'https://wiki.documentfoundation.org/ReleaseNotes'
    # }

    try {
      # $Context.CurrentState.Locale += [ordered]@{
      #   Locale = 'zh-CN'
      #   Key    = 'ReleaseNotesUrl'
      #   Value  = $ReleaseNotesUrlCN = Get-RedirectedUrl -Uri "https://hub.libreoffice.org/ReleaseNotes/?LOvers=$($Context.CurrentState.Version.Split('.')[0..1] -join '.')&LOlocale=zh-CN"
      # }

      # if ($ReleaseNotesUrlCN.Contains(($Context.CurrentState.Version.Split('.')[0..1] -join '.'))) {
      #   $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrlCN | ConvertFrom-Html

      #   # Remove images and footnotes
      #   $Object3.SelectNodes('.//*[contains(@class, "gallery")]').ForEach({ $_.Remove() })
      #   # ReleaseNotes (zh-CN)
      #   $Context.CurrentState.Locale += [ordered]@{
      #     Locale = 'zh-CN'
      #     Key    = 'ReleaseNotes'
      #     Value  = $Object3.SelectNodes('//*[name()="mw:tocplace"]/following-sibling::*') | Get-TextContent | Format-Text
      #   }
      # } else {
      #   Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
      # }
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
      $Context.CurrentState = $Context.LastState

      $Prefix2 = 'https://downloadarchive.documentfoundation.org/libreoffice/old/'
      $Context.CurrentState.Installer = @(
        [ordered]@{
          Architecture = 'x86'
          InstallerUrl = "${Prefix2}$($Context.LastState.RealVersion)/win/x86/LibreOffice_$($Context.LastState.RealVersion)_Win_x86.msi"
        }
        [ordered]@{
          Architecture = 'x64'
          InstallerUrl = "${Prefix2}$($Context.LastState.RealVersion)/win/x86_64/LibreOffice_$($Context.LastState.RealVersion)_Win_x86-64.msi"
        }
        [ordered]@{
          Architecture = 'arm64'
          InstallerUrl = "${Prefix2}$($Context.LastState.RealVersion)/win/aarch64/LibreOffice_$($Context.LastState.RealVersion)_Win_aarch64.msi"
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
