param($Context)

# $Object1 = Invoke-WebRequest -Uri 'https://www.flowjo.com/version.txt'
$Object1 = Invoke-WebRequest -Uri 'https://flowjo.com/flowjo/download'

$InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$RealVersion = [version]$Context.CurrentState.Version
if ($RealVersion.Build -eq -1) { $RealVersion = [version]::new($RealVersion.Major, $RealVersion.Minor, 0, 0) }
if ($RealVersion.Revision -eq -1) { $RealVersion = [version]::new($RealVersion.Major, $RealVersion.Minor, $RealVersion.Build, 0) }
$Context.CurrentState.RealVersion = $RealVersion.ToString()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesUrl = "https://docs.flowjo.com/flowjo/getting-acquainted/$($Context.CurrentState.Version.Split('.')[0..1] -join '-')-release-notes/$($Context.CurrentState.Version.Split('.')[0..1] -join '-')-exhaustive-release-notes/"
    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectSingleNode('//section[@class="post_content"]') | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
