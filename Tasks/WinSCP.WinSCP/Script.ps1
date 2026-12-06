param($Context)

$ProjectName = 'winscp'
$RootPath = '/WinSCP/'
$PatternPath = '(\d+(?:\.\d+)+)/'
$PatternFilename = 'WinSCP-.+\.(?:msi|exe)'

$Object1 = Invoke-RestMethod -Uri "https://sourceforge.net/projects/${ProjectName}/rss?path=${RootPath}"
$Assets = $Object1.Where({ $_.title.'#cdata-section' -match "^$([regex]::Escape($RootPath))${PatternPath}${PatternFilename}$" })

# Installer
$Asset = $Assets.Where({ $_.title.'#cdata-section'.EndsWith('.exe') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = $Asset.link | ConvertTo-UnescapedUri
}
$VersionInno = [regex]::Match($Asset.title.'#cdata-section', "^$([regex]::Escape($RootPath))${PatternPath}${PatternFilename}").Groups[1].Value

$Asset = $Assets.Where({ $_.title.'#cdata-section'.EndsWith('.msi') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $Asset.link | ConvertTo-UnescapedUri
}
$VersionMSI = [regex]::Match($Asset.title.'#cdata-section', "^$([regex]::Escape($RootPath))${PatternPath}${PatternFilename}").Groups[1].Value

if ($VersionInno -ne $VersionMSI) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: Inno: ${VersionInno}, MSI: ${VersionMSI}"
  return
}

# Version
$Context.CurrentState.Version = $VersionInno

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Asset.pubDate, 'ddd, dd MMM yyyy HH:mm:ss "UT"', (Get-Culture -Name 'en-US')) | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://winscp.net/eng/docs/history' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//header[contains(./h2, '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
