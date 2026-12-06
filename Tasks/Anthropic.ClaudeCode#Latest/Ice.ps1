param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageLocale -cne 'en-US') { return $Found }

$Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/anthropics/claude-code/HEAD/CHANGELOG.md' -ErrorAction Stop |
  Convert-MarkdownToHtml -ErrorAction Stop
$Title = $Changelog.SelectNodes('/h2') | Where-Object { $_ -and $_.InnerText.Trim() -ceq $Target.SourceVersion } | Select-Object -First 1
if ($Title) {
  $Nodes = for ($Node = $Title.NextSibling; $Node -and $Node.Name -notin 'h1', 'h2'; $Node = $Node.NextSibling) { $Node }
  $Text = $Nodes | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
  if (![string]::IsNullOrWhiteSpace($Text)) { $Found.ReleaseNotes = $Text }
}
return $Found
