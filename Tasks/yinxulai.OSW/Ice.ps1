param($Target, $Lookup, $Fields, $Response)

$Tag = $Lookup.Tag
$ReleaseId = [string]$Lookup.ReleaseId
if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageIdentifier -cne 'yinxulai.OSW' -or
    $Target.PackageLocale -cne 'en-US' -or $Tag -isnot [string] -or
    $Tag -notmatch '\Av?[0-9]+(?:\.[0-9]+)+\z' -or ($Tag -replace '^v') -cne $Target.SourceVersion -or
    $Target.SourceVersion -cne $Target.PackageVersion -or $ReleaseId -notmatch '\A[1-9][0-9]*\z') { return @{} }

$Uri = "https://api.github.com/repos/yinxulai/osw/releases/$ReleaseId"
if ($null -eq $Response) { $Response = Invoke-GitHubApi -Uri $Uri }
if ($Response.tag_name -cne $Tag -or [string]$Response.id -cne $ReleaseId -or $Response.url -ine $Uri -or
    $Response.draft -or [string]::IsNullOrWhiteSpace($Response.body)) { return @{} }

$ReleaseNotesObject = $Response.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' -ErrorAction Stop
$Skip = $false
$SkippedHeadingLevel = 0
$ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
  if ($Node.Name -match '^h([1-6])$') {
    $HeadingLevel = [int]$Matches[1]
    if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
      $Skip = $Node.InnerText -match 'Downloads'
      if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
    }
  }
  if (-not $Skip) { $Node }
}
$Notes = $ReleaseNotesNodes | Get-TextContent -ErrorAction Stop | Format-Text
if (![string]::IsNullOrWhiteSpace($Notes)) { return @{ ReleaseNotes = $Notes } }
return @{}
