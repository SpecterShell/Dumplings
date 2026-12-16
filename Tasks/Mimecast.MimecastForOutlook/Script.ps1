param($Context)

$ExportMimecastDownloadPage = Get-DumplingsTaskExport -From '#Mimecast' -Key 'MimecastDownloadPage' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = $ExportMimecastDownloadPage.SelectSingleNode('//tr[contains(./td[1], "Mimecast for Outlook")]/td[2]//a[contains(., "32-bit")]').Attributes['href'].Value | ConvertTo-HtmlDecodedText
}
$HttpClient = [System.Net.Http.HttpClient]::new()
$HttpRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $InstallerX86.InstallerUrl)
$HttpResponse = $HttpClient.Send($HttpRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)
$VersionX86 = [regex]::Match(($HttpResponse.Content.Headers.ContentDisposition.FileName | ConvertTo-UnescapedUri), '(\d+(?:\.\d+)+)').Groups[1].Value
$HttpRequest.Dispose()
$HttpResponse.Dispose()

$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = $ExportMimecastDownloadPage.SelectSingleNode('//tr[contains(./td[1], "Mimecast for Outlook")]/td[2]//a[contains(., "64-bit")]').Attributes['href'].Value | ConvertTo-HtmlDecodedText
}
$HttpRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $InstallerX64.InstallerUrl)
$HttpResponse = $HttpClient.Send($HttpRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)
$VersionX64 = [regex]::Match(($HttpResponse.Content.Headers.ContentDisposition.FileName | ConvertTo-UnescapedUri), '(\d+(?:\.\d+)+)').Groups[1].Value
$HttpRequest.Dispose()
$HttpResponse.Dispose()

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: ${VersionX86}, x64: ${VersionX64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
    $Installer['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.msi') }, 'First')[0].FullName.Replace('/', '\') })
    $ZipFile.Dispose()
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
