param($Target, $Lookup, [string[]]$Fields, $Response)

$found = @{}
if ($Target.PackageLocale -cne 'en-US' -or $Lookup.Page -cnotmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') { return $found }
$url = "https://www.adinstruments.com/support/downloads/windows/$($Lookup.Page)"
if ($null -eq $Response) { $Response = Invoke-WebRequest -Uri $url -ErrorAction Stop }
$page = $Response | ConvertFrom-Html -ErrorAction Stop
$title = $page.SelectSingleNode("//h1[@class='page-title']") ?? $page.SelectSingleNode("//*[contains(@id, 'pagetitle')]")
# These product pages roll forward. A similar version (2.10 versus 2.1) is not a match.
if (!$title -or $title.InnerText -notmatch "(?:^|\s)$([regex]::Escape($Target.SourceVersion))(?:\s|$)") { return $found }
if ('ReleaseNotes' -in $Fields) {
  $nodes = $page.SelectNodes('//div[@class="field__label" and contains(., "Release Notes")]/following-sibling::node()')
  if ($nodes) { $found.ReleaseNotes = $nodes | Get-TextContent | Format-Text }
}
if ('ReleaseNotesUrl' -in $Fields) {
  $link = $page.SelectSingleNode('//a[contains(., "Release Notes") and contains(@href, ".pdf")]')
  if ($link) { $found.ReleaseNotesUrl = [uri]::new([uri]$url, $link.GetAttributeValue('href', '')).AbsoluteUri | ConvertTo-Https }
}
return $found
