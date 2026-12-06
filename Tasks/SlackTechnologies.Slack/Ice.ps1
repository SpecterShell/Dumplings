param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ($Target.PackageLocale -cne 'en-US') { return $Found }
if ($null -eq $Response) { $Response = @(Invoke-RestMethod -Uri 'https://slack.com/release-notes/windows/rss' -ErrorAction Stop) }
$TitlePattern = '^Slack {0}(?: \(\d{{2}}/\d{{2}}/\d{{4}}\))?$' -f [regex]::Escape($Target.SourceVersion)
$Item = $Response | Where-Object { $($_['title'])?.InnerText -cmatch $TitlePattern } | Select-Object -First 1
if (!$Item) { return $Found }

if ('ReleaseTime' -in $Fields) {
  $Date = [datetimeoffset]::MinValue
  if ([datetimeoffset]::TryParse(($Item['pubDate'])?.InnerText, [cultureinfo]::InvariantCulture, 'AssumeUniversal', [ref]$Date)) { $Found.ReleaseTime = $Date.UtcDateTime }
}
if ('ReleaseNotesUrl' -in $Fields) { $Found.ReleaseNotesUrl = ($Item['link'])?.InnerText }
if ('ReleaseNotes' -in $Fields) {
  $Html = ($Item.SelectSingleNode("*[local-name()='encoded']"))?.InnerText
  if (-not [string]::IsNullOrWhiteSpace($Html)) {
    $Document = $Html | ConvertFrom-Html -ErrorAction Stop
    $Nodes = @(for ($Node = $Document.FirstChild; $Node -and -not ($Node.Name -eq 'h3' -and $Node.InnerText.Contains('Downloads')); $Node = $Node.NextSibling) { $Node })
    if ($Nodes.Count) { $Found.ReleaseNotes = $Nodes | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop }
  }
}
return $Found
