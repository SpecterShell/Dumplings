param($Context)

$Document = Invoke-WebRequest -Uri 'https://www.memoq.com/release-notes/' | ConvertFrom-Html

# The first release card whose download menu contains the memoQ translator pro installer
$Item = $null
$InstallerUrl = $null
foreach ($Node in $Document.SelectNodes("//div[contains(concat(' ', normalize-space(@class), ' '), ' list-item ')]")) {
  $DownloadButton = $Node.SelectSingleNode(".//button[@data-download]")
  if (-not $DownloadButton) { continue }

  $DataDownload = [System.Net.WebUtility]::HtmlDecode($DownloadButton.Attributes['data-download'].Value) | ConvertFrom-Json
  $DownloadEntry = $DataDownload.PSObject.Properties | Where-Object { $_.Value.name -eq 'memoQ translator pro' } | Select-Object -First 1
  if ($DownloadEntry) {
    # The thank-you link carries a Base64 token whose tail is the real installer URL
    $DownloadToken = [regex]::Match([string]$DownloadEntry.Value.download_link.url, 'download=([^&]+)').Groups[1].Value
    $DecodedDownload = $DownloadToken | ConvertFrom-Base64
    $Item = $Node
    $InstallerUrl = ($DecodedDownload -split '--')[-1]
    break
  }
}
if (-not $Item) { throw 'No memoQ translator pro release was found on the release notes page.' }

# Version
$Context.CurrentState.Version = $Item.SelectSingleNode(".//div[@class='title']").InnerText.Trim() -replace '^memoQ\s+'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Item.SelectSingleNode(".//div[@class='date']").InnerText.Trim(), 'yyyy\.MM\.dd\.', [cultureinfo]::InvariantCulture).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.memoq.com/release-notes/'
    }

    $ReleaseNotesCard = $Document.SelectSingleNode("//div[contains(concat(' ', normalize-space(@class), ' '), ' releases-accordion__item ')][.//p[contains(@class, 'js-accordion-title')][normalize-space(text()) = '$($Context.CurrentState.Version)']]")
    if ($ReleaseNotesCard) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCard.SelectSingleNode(".//div[contains(@class, 'release-card__body')]") | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://www.memoq.com/release-notes/#' + $Item.Attributes['id'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
