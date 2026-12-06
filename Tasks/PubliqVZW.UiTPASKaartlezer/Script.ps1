param($Context)

$DownloadPage = 'https://files.uitpas.be/uitpas_balie_plugin.html'
$Object1 = Invoke-WebRequest -Uri $DownloadPage

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $DownloadPage $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('kaartlezer') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://files.uitpas.be/uitpas_balie_plugin_update.xml' | Read-ResponseContent | ConvertFrom-Xml
    $Object3 = $Object2.rss.channel.item.Where({ try { $_.title -match "(?<![\d.])v$([regex]::Escape($Context.CurrentState.Version))(?![\d.])" } catch {} }, 'First')

    if ($Object3) {
      $Description = $Object3[0].description | ConvertFrom-Html

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object3[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (nl-BE)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'nl-BE'
        Key    = 'ReleaseNotes'
        Value  = $Description.SelectNodes('//p') | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (nl-BE)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'nl-BE'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object3[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (nl-BE) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
