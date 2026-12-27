param($Context)

$Prefix = 'https://www.bullzip.com/products/pdf/download.php'

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)

  $null = Open-PlaywrightPage -Page $Page -Uri $Prefix
  Read-PlaywrightLocator -Page $Page -Selector 'xpath=//a[contains(@href, ".exe") and contains(@href, "BullzipPDFPrinter")]' -Property Attribute -AttributeName href
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1 | Split-Uri -LeftPart 'Path'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.bullzip.com/products/pdf/info.php'
    }

    $Object2 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri $Prefix
      Invoke-PlaywrightJavaScript -Page $Page -Expression 'async () => await fetch("https://www.bullzip.com/products/pdf/rss.php").then((response) => response.text())'
    } | ConvertFrom-Xml
    $Object3 = $Object2.rss.channel.item.Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object3) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object3[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].description | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object3[0].link | ConvertTo-Https
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
