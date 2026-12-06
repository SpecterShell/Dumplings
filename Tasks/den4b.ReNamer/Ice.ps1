param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ($Target.PackageLocale -cne 'en-US') { return $Found }
if ($null -eq $Response) { $Response = @(Invoke-RestMethod -Uri 'https://www.den4b.com/news.atom' -ErrorAction Stop) }
$Item = $Response | Where-Object { $($_['title'])?.InnerText -ceq "ReNamer $($Target.SourceVersion)" } | Select-Object -First 1
if (!$Item) { return $Found }

if ('ReleaseNotes' -in $Fields) {
  $Html = ($Item['content'])?.InnerText
  if (-not [string]::IsNullOrWhiteSpace($Html)) {
    $Found.ReleaseNotes = $Html | ConvertFrom-Html -ErrorAction Stop | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
  }
}
return $Found
