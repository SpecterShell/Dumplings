param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://aus.basilisk-browser.org/?application=basilisk&arch=WINNT_x86-msvc&channel=release&force=1'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://aus.basilisk-browser.org/?application=basilisk&arch=WINNT_x86_64-msvc&channel=release&force=1'

if ($Object1.updates.update.appVersion -ne $Object2.updates.update.appVersion) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.updates.update.appVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.updates.update.appVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.updates.update.appVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://dl.basilisk-browser.org/basilisk-$($Object1.updates.update.buildID).win32.installer.exe"
  ProductCode  = "Basilisk $($Context.CurrentState.Version) (x86 en-US)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://dl.basilisk-browser.org/basilisk-$($Object2.updates.update.buildID).win64.installer.exe"
  ProductCode  = "Basilisk $($Context.CurrentState.Version) (x64 en-US)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.basilisk-browser.org/releasenotes.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//*[@class='rn-header' and contains(text(), '$($Object2.updates.update.displayVersion)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::*[@class="rn-date"]')
      if ($ReleaseTimeNode) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseTimeNode.InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseTimeNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
