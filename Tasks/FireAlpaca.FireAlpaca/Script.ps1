param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://firealpaca.com/download/win64' -Method Head
$FileName = [System.Net.Http.Headers.ContentDispositionHeaderValue]::Parse($Object1.Headers.'Content-Disposition'[0]).FileName

# Version
$Context.CurrentState.Version = [regex]::Match($FileName, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  # InstallerUrl  = Join-Uri 'https://firealpaca.com/bin/' $FileName
  InstallerUrl  = 'https://firealpaca.com/download/win64'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://firealpaca.com/download/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[@class='download-history__container' and contains(./div[@class='download-history__body'], '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesNode.SelectSingleNode('./div[@class="download-history__body"]').InnerText, '(20\d{2}\W+\d{1,2}\W+\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./*[@class="download-history__lists"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
