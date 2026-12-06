param($Context)

$VersionMatches = [regex]::Match((Get-RedirectedUrl -Uri 'https://www.visual-paradigm.com/downloads/vp/Visual_Paradigm_Win64.exe'), '/vp(\d+(?:\.\d+)+)/(\d+)/')
# Version
$Context.CurrentState.Version = "$($VersionMatches.Groups[1].Value).$($VersionMatches.Groups[2].Value)"
# RealVersion
$Context.CurrentState.RealVersion = $VersionMatches.Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.visual-paradigm.com/downloads/vp$($VersionMatches.Groups[1].Value)/Visual_Paradigm_Win64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    $ReleaseNotesUrl = "https://www.visual-paradigm.com/aboutus/newsreleases/vp$($VersionMatches.Groups[1].Value.Replace('.', '')).jsp"

    $Object1 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }
    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://www.visual-paradigm.com/cn/aboutus/newsreleases/vp$($VersionMatches.Groups[1].Value.Replace('.', '')).jsp"
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.SelectSingleNode('//td[@class="content"]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
