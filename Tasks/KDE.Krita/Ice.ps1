param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
# A supplied dictionary also records an unsuccessful discovery lookup without fetching twice.
$Item = if ($null -ne $Response) { $Response.Item } else {
  & "$PSScriptRoot/Read-ReleaseItem.ps1" -Version $Target.SourceVersion -Locale $Target.PackageLocale
}
if (!$Item) { return $Found }

if ('ReleaseTime' -in $Fields) {
  $Date = [datetimeoffset]::MinValue
  if ([datetimeoffset]::TryParse(($Item['pubDate'])?.InnerText, [cultureinfo]::InvariantCulture, 'AssumeUniversal', [ref]$Date)) {
    $Found.ReleaseTime = $Date.UtcDateTime
  }
}
if ('ReleaseNotes' -in $Fields) {
  $Html = ($Item['description'])?.InnerText
  if (![string]::IsNullOrWhiteSpace($Html)) {
    $Document = $Html | ConvertFrom-Html -ErrorAction Stop
    # Older release posts append the version to the download heading ID.
    $Nodes = @(for ($Node = $Document.FirstChild; $Node -and $Node.Id -cnotmatch '^(?:download|\u4e0b\u8f7d)(?:-|$)'; $Node = $Node.NextSibling) { $Node })
    if ($Nodes.Count) { $Found.ReleaseNotes = $Nodes | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop }
  }
}
return $Found
