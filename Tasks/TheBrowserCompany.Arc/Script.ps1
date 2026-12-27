param($Context)

# x64
$Object1 = Invoke-RestMethod -Uri 'https://releases.arc.net/windows/prod/Arc.appinstaller'
# arm64
$Object2 = Invoke-RestMethod -Uri 'https://releases.arc.net/windows/prod/Arc.arm64.appinstaller'

if ($Object1.AppInstaller.Version -ne $Object2.AppInstaller.Version) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.AppInstaller.Version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.AppInstaller.Version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.Version
$ShortVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.' -replace '(\.0+)+$'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.AppInstaller.MainPackage.Uri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.AppInstaller.MainPackage.Uri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $Object3 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)
      $null = Open-PlaywrightPage -Page $Page -Uri 'https://arc.net/windows/release-notes'
      Read-PlaywrightPageContent -Page $Page
    } | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//p[contains(text(), 'V${ShortVersion}') or contains(text(), 'V.${ShortVersion}')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('./preceding-sibling::h2[1]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
