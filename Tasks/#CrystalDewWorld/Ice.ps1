param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ('ReleaseNotes' -cnotin $Fields) { return $Found }
$Language = switch -CaseSensitive ($Target.PackageLocale) {
  'en-US' { 'en' }
  'ja-JP' { 'ja' }
}
if (!$Language) { return $Found }

$Packages = @{
  CrystalDiskInfo = @('StandardEdition', 'AoiEdition', 'KureiKeiEdition', 'ShizukuEdition')
  CrystalDiskMark = @('StandardEdition', 'AoiEdition', 'ShizukuEdition')
  CrystalMarkRetro = @('StandardEdition', 'AoiEdition', 'ShizukuEdition')
}
$ProductMatch = [regex]::Match($Target.PackageIdentifier, '^CrystalDewWorld\.(?<Product>CrystalDiskInfo|CrystalDiskMark|CrystalMarkRetro)(?:\.(?<Edition>[A-Za-z]+Edition))?$')
if (!$ProductMatch.Success) { return $Found }
$Product = $ProductMatch.Groups['Product'].Value
$Edition = $ProductMatch.Groups['Edition'].Success ? $ProductMatch.Groups['Edition'].Value : 'StandardEdition'
if ($Edition -cnotin $Packages[$Product]) { return $Found }
$Slug = $Product.ToLowerInvariant()
$Url = "https://crystalmark.info/$Language/software/$Slug/$Slug-history/"

if ($null -eq $Response) {
  $Session = Get-Variable -Name DumplingsSessionStorage -Scope Global -ValueOnly -ErrorAction Ignore
  $Histories = if ($null -ne $Session) {
    if (!$Session.Contains('CrystalDewWorldHistory')) { $Session['CrystalDewWorldHistory'] = @{} }
    $Session['CrystalDewWorldHistory']
  }
  $Document = if ($null -ne $Histories) { $Histories[$Url] }
  if (!$Document) {
    $Document = (Invoke-WebRequest -Uri $Url -ErrorAction Stop).Content | ConvertFrom-Html -ErrorAction Stop
    if ($null -ne $Histories) { $Histories[$Url] = $Document }
  }
} else { $Document = $Response | ConvertFrom-Html -ErrorAction Stop }

$Version = [regex]::Escape($Target.SourceVersion)
$HeadingPattern = "^\s*$Version\s+\[\d{4}/\d{1,2}/\d{1,2}\]\s*$"
# Retro's Japanese page uses both h2 and h3 for releases; series headings have no date.
$Headings = @($Document.SelectNodes('//div[contains(concat(" ", normalize-space(@class), " "), " entry ")]/*[self::h2 or self::h3]') |
    Where-Object { $_.InnerText -cmatch $HeadingPattern })
if ($Headings.Count -ne 1) { return $Found }

$EditionNames = @{
  StandardEdition = '(?:standard|normal)\s+edition|\u901a\u5e38\u7248'
  AoiEdition = 'Aoi\s+Edition'
  KureiKeiEdition = 'Kurei\s*Kei\s+Edition'
  ShizukuEdition = 'Shizuku\s+Edition'
}
function Test-CrystalEditionNote ([string]$Text) {
  if ($Text -notmatch '\sEdition(?![a-z])|\u901a\u5e38\u7248') { return $true }
  return $Text -match "(?<![a-z])(?:$($EditionNames[$Edition]))(?![a-z])"
}

$Notes = for ($Node = $Headings[0].NextSibling; $Node -and $Node.Name -cnotin 'h1', 'h2', 'h3'; $Node = $Node.NextSibling) {
  if ($Node.Name -cin 'ul', 'ol') {
    # Other editions in this run still use the original cached history.
    $List = $Node.CloneNode($true)
    foreach ($Item in @($List.SelectNodes('./li'))) {
      if ($Item -and !(Test-CrystalEditionNote $Item.InnerText)) { $Item.Remove() }
    }
    if ($List.SelectSingleNode('./li')) { $List }
  } elseif (Test-CrystalEditionNote $Node.InnerText) { $Node.CloneNode($true) }
}
if ($Notes) { $Found.ReleaseNotes = $Notes | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop }
return $Found
