param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
$Version = [string]$Target.SourceVersion
if ($Target.PackageLocale -cne 'en-US' -or $Version -notmatch '^\d+(?:\.\d+)+$') { return $Found }
$NotesPage = 'https://delta.dev/docs/whats-in-the-latest'
if ($null -eq $Response) { $Response = (Invoke-WebRequest -Uri $NotesPage -ErrorAction Stop).Content }
$Document = $Response | ConvertFrom-Html -ErrorAction Stop
$Heading = $Document.SelectSingleNode("//h2[@id='$Version']")
if (!$Heading) { return $Found }

if ('ReleaseNotesUrl' -in $Fields) { $Found.ReleaseNotesUrl = "$NotesPage#$Version" }
if ('ReleaseNotes' -in $Fields) {
  # Delta's subsections are also h2 elements, with IDs ending in --section-name.
  $Nodes = @(for ($Node = $Heading.NextSibling; $Node -and -not ($Node.Name -eq 'h2' -and $Node.Id -match '^\d+(?:\.\d+)+$'); $Node = $Node.NextSibling) { $Node })
  if ($Nodes.Count) { $Found.ReleaseNotes = $Nodes | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop }
}
return $Found
