param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
$Version = [string]$Target.SourceVersion
if ($Target.PackageLocale -cne 'en-US' -or $Version -notmatch '^\d+\.\d+\.\d+\.\d+$') { return $Found }

$VersionTokens = [regex]::Escape($Version)
if ($Version -match '^3\.1\.0\.\d+$') {
  # Drumlin sometimes combines the final two components, e.g. 3.1.046 for 3.1.0.46.
  $VersionTokens += '|' + [regex]::Escape($Version.Remove($Version.LastIndexOf('.'), 1))
}
$VersionPattern = "(?<![\d.])(?:$VersionTokens)(?![\d.])"
if ($null -eq $Response) {
  $Response = (Invoke-WebRequest -Uri 'https://www.drumlinsecurity.com/releasenotes.php' -ErrorAction Stop).Content
}
$Document = $Response | ConvertFrom-Html -ErrorAction Stop
$Sections = @($Document.SelectNodes('//h4') | Where-Object {
    $_.InnerText -match '^\s*Javelin3(?:\s+and\s+Javelin3Pro)?\s+for\s+Windows\b' -and $_.InnerText -match $VersionPattern
  })
if ($Sections.Count -ne 1) { return $Found }
$Section = $Sections[0]

if ('ReleaseNotes' -in $Fields) {
  $Nodes = @(for ($Node = $Section.NextSibling; $Node -and $Node.Name -notmatch '^h[1-4]$'; $Node = $Node.NextSibling) { $Node })
  if ($Nodes.Count) {
    $Notes = $Nodes | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
    if (-not [string]::IsNullOrWhiteSpace($Notes)) { $Found.ReleaseNotes = $Notes }
  }
}
if ('ReleaseTime' -in $Fields) {
  # A group can list several releases. Only a full date adjacent to this version is evidence.
  $DateText = [regex]::Match($Section.InnerText, "$VersionPattern\s*\(\s*(?<Date>[a-zA-Z]+\s+\d{1,2}(?:st|nd|rd|th)?\s+20\d{2})\s*\)").Groups['Date'].Value
  $DateText = $DateText -replace '(?<=\d)(?:st|nd|rd|th)\b' -replace '^Sept\b', 'Sep' -replace '\s+', ' '
  $Date = [datetime]::MinValue
  if ([datetime]::TryParseExact($DateText, [string[]]@('MMMM d yyyy', 'MMM d yyyy'), [cultureinfo]::GetCultureInfo('en-US'), 'None', [ref]$Date)) {
    $Found.ReleaseTime = $Date.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
  }
}
return $Found
