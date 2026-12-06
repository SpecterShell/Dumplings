param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://accoblobstorageus.blob.core.windows.net/software/version/konnect/knt_win.json'

# Version
$Context.CurrentState.Version = "$($Object1.version_major).$($Object1.version_minor).$($Object1.version_build)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_date.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    <#
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Prefix = 'https://www.kensington.com/software/kensington-konnect/'
    }

    $Object2 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)
      $null = Open-PlaywrightPage -Page $Page -Uri $Prefix
      Read-PlaywrightPageContent -Page $Page
    } | Get-EmbeddedLinks

    $ReleaseNotesUrlLink = $Object2.Where({ try { $_.href.EndsWith('.pdf') -and $_.href.Contains('truehue') -and $_.href.Contains('release-note') } catch {} }, 'First')
    if ($ReleaseNotesUrlLink) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = Join-Uri $Prefix $ReleaseNotesUrlLink[0].href
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) for version $($Context.CurrentState.Version)"
    }
    #>
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
