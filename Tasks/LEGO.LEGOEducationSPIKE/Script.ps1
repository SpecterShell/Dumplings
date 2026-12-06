param($Context)

# Global
$Object1 = Invoke-RestMethod -Uri 'https://education.lego.com/page-data/en-us/downloads/spike-app/software/page-data.json'
$Object2 = $Object1.result.pageContext.page.spots.Where({ $_.__dataType -eq 'downloadSection' }, 'First')[0].items.Where({ $_.software.device -eq 'Windows 10' }, 'First')[0].software.language.Where({ $_.__downloadType -eq 'file' }, 'First')[0]
$Version1 = $Object2.version

# China
# $Object3 = Invoke-RestMethod -Uri 'https://legoeducation.cn/page-data/zh-cn/downloads/spike-app/software/page-data.json'
# $Object4 = $Object3.result.pageContext.page.spots.Where({ $_.__dataType -eq 'downloadSection' }, 'First')[0].items.Where({ $_.software.device -eq 'Windows 10' }, 'First')[0].software.language.Where({ $_.__downloadType -eq 'file' }, 'First')[0]
# $Version2 = $Object4.version

# if ($Version1 -ne $Version2) {
#   Write-DumplingsTaskLog -Context $Context -Message "Global version: ${Version1}"
#   Write-DumplingsTaskLog -Context $Context -Message "China version: ${Version2}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Version1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.url
}
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerLocale = 'zh-CN'
#   InstallerUrl    = Join-Uri 'https://legoeducation.cn/' $Object4.url
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $ReleaseNotesLinks = ($Object1.result.pageContext.page.spots.Where({ $_.__dataType -eq 'downloadSection' }, 'First')[0].appReleaseNotes | ConvertFrom-Markdown).Html | Get-EmbeddedLinks
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesLinks.Where({ $_.outerHTML.Contains($Context.CurrentState.Version) }, 'First')[0].href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
