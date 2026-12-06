param($Target, $Lookup, $Fields, $Response)

$Tag = $Lookup.Tag
if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageLocale -cne 'en-US' -or
    $Tag -notmatch '\Av?[0-9]+(?:\.[0-9]+)+\z' -or ($Tag -replace '^v') -cne $Target.SourceVersion -or
    $Target.SourceVersion -cne $Target.PackageVersion) { return @{} }

if ($null -eq $Response) {
  $Response = Invoke-GitHubApi -Uri "https://api.github.com/repos/eigent-ai/eigent/releases/tags/$([Uri]::EscapeDataString($Tag))"
}
if ($Response.tag_name -cne $Tag -or [string]::IsNullOrWhiteSpace($Response.body)) { return @{} }

$Notes = $Response.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' -ErrorAction Stop | Get-TextContent -ErrorAction Stop | Format-Text
if (-not [string]::IsNullOrWhiteSpace($Notes)) { return @{ ReleaseNotes = $Notes } }
return @{}
