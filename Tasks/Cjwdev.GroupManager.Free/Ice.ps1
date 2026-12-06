param($Target, $Lookup, [string[]]$Fields, $Response)

if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageIdentifier -cne 'Cjwdev.GroupManager.Free' -or
  $Target.PackageLocale -cne 'en-US' -or $Target.PackageVersion -cne $Target.SourceVersion) {
  return @{}
}

$Reader = [IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://cjwdev.com/Software/GroupMan/VersionHistory.txt' -MaximumRedirection 0 -ErrorAction Stop).RawContentStream)
try {
  $Notes = & "$PSScriptRoot/../Cjwdev.Changelog/Read-ReleaseNotes.ps1" -Text $Reader.ReadToEnd() -Product 'VERSION HISTORY FOR GROUP MANAGER' -Version $Target.SourceVersion
} finally { $Reader.Dispose() }

if (![string]::IsNullOrWhiteSpace($Notes)) { return @{ ReleaseNotes = $Notes } }
return @{}
