param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ($Target.PackageLocale -cne 'en-US') { return $Found }
if ($null -eq $Response) { $Response = @(Invoke-RestMethod -Uri 'https://apps.kde.org/haruna/index.xml' -ErrorAction Stop) }
$Item = $Response | Where-Object { $($_['title'])?.InnerText -ceq "Release $($Target.SourceVersion) of Haruna" } | Select-Object -First 1
if (!$Item) { return $Found }

if ('ReleaseNotes' -in $Fields) {
  $Html = ($Item['description'])?.InnerXml
  if (-not [string]::IsNullOrWhiteSpace($Html)) {
    $Found.ReleaseNotes = $Html | ConvertFrom-Html -ErrorAction Stop | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
  }
}
return $Found
