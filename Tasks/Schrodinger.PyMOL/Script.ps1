param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://pymol.org/' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  ($Object1.SelectSingleNode('//*[@id="download"]').InnerText | ConvertTo-HtmlDecodedText),
  'Version (\d+(?:\.\d+)+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//*[@id="download"]//a[contains(@href, ".exe")]').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match(
        $Object1.SelectSingleNode('//*[@id="download"]').InnerText,
        'Updated ([a-zA-Z]+\W+\d{1,2}[a-zA-Z]+\W+20\d{1,2})'
      ).Groups[1].Value,
      [string[]]@(
        "MMM d'st' yyyy", "MMMM d'st' yyyy",
        "MMM d'nd' yyyy", "MMMM d'nd' yyyy",
        "MMM d'rd' yyyy", "MMMM d'rd' yyyy",
        "MMM d'th' yyyy", "MMMM d'th' yyyy"
      ),
      (Get-Culture -Name 'en-US'),
      [System.Globalization.DateTimeStyles]::None
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
