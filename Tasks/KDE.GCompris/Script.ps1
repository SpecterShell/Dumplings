param($Context)

$Prefix = 'https://download.kde.org/stable/gcompris/qt/windows/'

$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrlEXE = Join-Uri $Prefix ($Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('win64') } catch {} }).href | Sort-Object -Property { [Version][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1)
}
$VersionEXE = [regex]::Match($InstallerUrlEXE, '(\d+(?:\.\d+)+)').Groups[1].Value
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrlMSI = Join-Uri $Prefix ($Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('win64') } catch {} }).href | Sort-Object -Property { [Version][regex]::Match($_, '(\d+(?:\.\d+)+)').Groups[1].Value } -Bottom 1)
}
$VersionMSI = [regex]::Match($InstallerUrlMSI, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionEXE -ne $VersionEXE) {
  Write-DumplingsTaskLog -Context $Context -Message "EXE version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "MSI version: ${VersionMSI}"
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Inconsistent versions detected'
  return
}

# Version
$Context.CurrentState.Version = $VersionEXE

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://gcompris.net/news-en.html'
    }

    $Object2 = (Invoke-RestMethod -Uri 'https://www.gcompris.net/feed-en.xml').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object2) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object2[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2[0].description | ConvertFrom-Html | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object2[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://gcompris.net/news-zh_CN.html'
    }

    $Object3 = (Invoke-RestMethod -Uri 'https://www.gcompris.net/feed-zh_CN.xml').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object3) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= $Object3[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].description | ConvertFrom-Html | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object3[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (zh-CN) and ReleaseNotesUrl (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
