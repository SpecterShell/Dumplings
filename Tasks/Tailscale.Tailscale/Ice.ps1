param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ($Target.PackageLocale -cne 'en-US') { return $Found }
if ($null -eq $Response) { $Response = @(Invoke-RestMethod -Uri 'https://tailscale.com/changelog/index.xml' -ErrorAction Stop) }
$Item = $Response | Where-Object { ($_['title'])?.InnerText -ceq "Tailscale v$($Target.SourceVersion)" } | Select-Object -First 1
if (!$Item) { return $Found }

if ('ReleaseTime' -in $Fields) {
  $Date = [datetimeoffset]::MinValue
  if ([datetimeoffset]::TryParse(($Item['pubDate'])?.InnerText, [cultureinfo]::InvariantCulture, 'AssumeUniversal', [ref]$Date)) { $Found.ReleaseTime = $Date.UtcDateTime }
}
if ('ReleaseNotesUrl' -in $Fields) { $Found.ReleaseNotesUrl = ($Item['link'])?.InnerText }
if ('ReleaseNotes' -in $Fields) {
  $Html = ($Item['description'])?.InnerText
  if (-not [string]::IsNullOrWhiteSpace($Html)) {
    $Found.ReleaseNotes = $Html | ConvertFrom-Html -ErrorAction Stop | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
  }
}
return $Found
