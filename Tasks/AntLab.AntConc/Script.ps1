param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.laurenceanthony.net/software/antconc/'

# Installer
$Link = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('AntConc4') } catch {} }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://www.laurenceanthony.net/software/antconc/' $Link.href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Link.outerHTML, '\((\d+(?:\.\d+)+)\)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Key   = 'ReleaseNotesUrl'
    #   Value = Join-Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl 'version_history.pdf'
    # }

    # LicenseUrl
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Key   = 'LicenseUrl'
    #   Value = Join-Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl 'license.pdf'
    # }
    # CopyrightUrl
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Key   = 'CopyrightUrl'
    #   Value = Join-Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl 'license.pdf'
    # }

    # Documentations
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'Documentations'
      Value = @(
        # [ordered]@{
        #   DocumentLabel = 'Help'
        #   DocumentUrl   = Join-Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl 'help.pdf'
        # }
        [ordered]@{
          DocumentLabel = 'Downloadable Guides'
          DocumentUrl   = 'https://www.laurenceanthony.net/software/antconc/#downloadable-guides'
        }
        [ordered]@{
          DocumentLabel = 'Video Tutorials'
          DocumentUrl   = 'https://www.laurenceanthony.net/software/antconc/#video-tutorials'
        }
        [ordered]@{
          DocumentLabel = 'FAQ'
          DocumentUrl   = 'https://www.laurenceanthony.net/software/antconc/#frequently-asked-questions-faq'
        }
      )
    }
    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        # [ordered]@{
        #   DocumentLabel = '帮助'
        #   DocumentUrl   = Join-Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl 'help.pdf'
        # }
        [ordered]@{
          DocumentLabel = '可下载指南'
          DocumentUrl   = 'https://www.laurenceanthony.net/software/antconc/#downloadable-guides'
        }
        [ordered]@{
          DocumentLabel = '视频教程'
          DocumentUrl   = 'https://www.laurenceanthony.net/software/antconc/#video-tutorials'
        }
        [ordered]@{
          DocumentLabel = '常见问题'
          DocumentUrl   = 'https://www.laurenceanthony.net/software/antconc/#frequently-asked-questions-faq'
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
