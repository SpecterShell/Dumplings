param($Target, $Lookup, [string[]]$Fields, $Response)

if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageIdentifier -cne 'Cjwdev.ServicePermissionsReporter' -or
  $Target.PackageLocale -cne 'en-US' -or $Target.PackageVersion -cne $Target.SourceVersion) {
  return @{}
}

$Feed = Invoke-RestMethod -Uri 'https://cjwdev-pub.s3.amazonaws.com/ServicePermissionsReporter/LatestVersion.xml' -MaximumRedirection 0 -ErrorAction Stop
if ($Feed -isnot [xml]) { return @{} }
$Notes = & "$PSScriptRoot/../Cjwdev.Changelog/Read-ReleaseNotes.ps1" -Xml $Feed -Product 'Service Permissions Reporter' -Version $Target.SourceVersion

if (![string]::IsNullOrWhiteSpace($Notes)) { return @{ ReleaseNotes = $Notes } }
return @{}
