param(
  [Collections.IDictionary]$Target,
  [string[]]$Fields,
  [string]$PackageIdentifier,
  [string]$ProductPath
)

$Found = @{}
$Version = [string]$Target.SourceVersion
if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageIdentifier -cne $PackageIdentifier -or
    $Target.PackageVersion -cne $Version -or $Version -notmatch '\A[0-9]+(?:\.[0-9]+)+\z') { return $Found }

switch -CaseSensitive ($Target.PackageLocale) {
  'en-US' { $Domain = 'www.redisant.com'; $DownloadLabel = '\ADownload\z' }
  'zh-CN' { $Domain = 'www.redisant.cn'; $DownloadLabel = '\A\u4e0b\u8f7d\z' }
  default { return $Found }
}

$PagePath = "$($ProductPath.TrimEnd('/'))/download"
$Response = Invoke-WebRequest -Uri "https://$Domain$PagePath" -MaximumRedirection 0 -ErrorAction Stop
if ($Response.StatusCode -ne 200) { return $Found }

$Document = $Response.Content | ConvertFrom-Html
$Logo = $Document.SelectSingleNode("//header//a[@id='logo']")
$DownloadLink = $Document.SelectSingleNode("//header//nav//a[@href='$PagePath']")
# Several English pages declare zh-CN on <html> despite serving English content.
if (!$Logo -or $Logo.GetAttributeValue('href', '') -cne $ProductPath -or
    !$DownloadLink -or [Net.WebUtility]::HtmlDecode($DownloadLink.InnerText).Trim() -cnotmatch $DownloadLabel) { return $Found }

$ReleaseRowClass = "contains(concat(' ', normalize-space(@class), ' '), ' download-li ')"
$Rows = @($Document.SelectNodes("//main//div[$ReleaseRowClass]/span[@class='version']") |
    Where-Object { $_ -and $_.InnerText.Trim() -ceq $Version })
if ($Rows.Count -ne 1) { return $Found }

# Only the immediately following notes list belongs to this release row.
$Notes = $Rows[0].ParentNode.SelectSingleNode("following-sibling::*[1][self::ul and contains(concat(' ', normalize-space(@class), ' '), ' update-ul ')]")
if ($Notes -and ![string]::IsNullOrWhiteSpace([Net.WebUtility]::HtmlDecode($Notes.InnerText))) {
  $NoteText = $Notes | Get-TextContent | Format-Text
  if (![string]::IsNullOrWhiteSpace($NoteText)) { $Found.ReleaseNotes = $NoteText }
}
return $Found
