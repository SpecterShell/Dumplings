param($Target, $Lookup, [string[]]$Fields, $Response)

if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageIdentifier -cne 'Cjwdev.ADPhotoEdit.Free' -or
  $Target.PackageLocale -cne 'en-US' -or $Target.PackageVersion -cne $Target.SourceVersion) {
  return @{}
}

$Feed = Invoke-RestMethod -Uri 'https://cjwdev.com/Software/ADPhotoEdit/LatestVersionFree.xml' -MaximumRedirection 0 -ErrorAction Stop
if ($Feed -isnot [xml]) { return @{} }
$Notes = & "$PSScriptRoot/../Cjwdev.Changelog/Read-ReleaseNotes.ps1" -Xml $Feed -Product 'AD Photo Edit Free Edition' -Version $Target.SourceVersion -FlatXml

if (![string]::IsNullOrWhiteSpace($Notes)) { return @{ ReleaseNotes = $Notes } }
return @{}
