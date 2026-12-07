param($Context)

$Prefix = 'https://kodi.tv/download/windows/'
$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent $Prefix | Join-String -Separator "`n"
$Object2 = Get-EmbeddedLinks -Content $Object1

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, 'Kodi v(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = [System.Web.HttpUtility]::ParseQueryString(([uri](Join-Uri $Prefix $Object2.Where({ try { $_.href.Contains('x86') } catch {} }, 'First')[0].href)).Query)['url'] | Split-Uri -LeftPart Path
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = [System.Web.HttpUtility]::ParseQueryString(([uri](Join-Uri $Prefix $Object2.Where({ try { $_.href.Contains('x64') } catch {} }, 'First')[0].href)).Query)['url'] | Split-Uri -LeftPart Path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://kodi.tv/blog/'
    }

    $Object3 = (Invoke-RestMethod -Uri 'https://kodi.tv/rss.xml').Where({ $_.title.'#cdata-section'.Contains("Kodi $($TaskUpdate.CandidateState.Version)") }, 'First')
    if ($Object3) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object3[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].encoded | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object3[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
