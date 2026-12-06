param($Context)

# $Object1 = Invoke-WebRequest -Uri 'https://download.teamviewer.com/download/update/TVMSIVersion15.txt'

# Version
$Context.CurrentState.Version = (Invoke-WebRequest -Uri 'https://download.teamviewer.com/download/update/TVVersion15.txt').Content | Split-LineEndings | ForEach-Object -Process { $_.Trim() } | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://download.teamviewer.com/download/version_$($Context.CurrentState.Version.Split('.')[0])x/TeamViewer_Setup_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://download.teamviewer.com/download/version_$($Context.CurrentState.Version.Split('.')[0])x/TeamViewer_Setup_x64_$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = "https://download.teamviewer.com/download/version_$($Context.CurrentState.Version.Split('.')[0])x/update/Update_msi_$($Context.CurrentState.Version).zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = "https://download.teamviewer.com/download/version_$($Context.CurrentState.Version.Split('.')[0])x/update/Update_msi_$($Context.CurrentState.Version)_x64.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = "https://download.teamviewer.com/download/version_$($Context.CurrentState.Version.Split('.')[0])x/update/Update_msi_$($Context.CurrentState.Version)_arm64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent "https://whatsnew.teamviewer.com/en/whatsnew/teamviewer-client/$($Context.CurrentState.Version.Replace('.', '-'))/full.json" | Join-String -Separator "`n" | ConvertFrom-Json

    $ReleaseNotes = @()
    if ($Object2.changelog.features.html) { $ReleaseNotes += "New Features`n$($Object2.changelog.features.html | ConvertFrom-Html | Get-TextContent)" }
    if ($Object2.changelog.improvements.html) { $ReleaseNotes += "Improvements`n$($Object2.changelog.improvements.html | ConvertFrom-Html | Get-TextContent)" }
    if ($Object2.changelog.bugfixes.html) { $ReleaseNotes += "Bugfixes`n$($Object2.changelog.bugfixes.html | ConvertFrom-Html | Get-TextContent)" }
    # ReleaseNotes (en-US)
    $Task.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes | Join-String -Separator "`n`n" | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = curl -fsSLA $DumplingsInternetExplorerUserAgent "https://whatsnew.teamviewer.com/de/whatsnew/teamviewer-client/$($Context.CurrentState.Version.Replace('.', '-'))/full.json" | Join-String -Separator "`n" | ConvertFrom-Json

    $ReleaseNotesDE = @()
    if ($Object3.changelog.features.html) { $ReleaseNotesDE += "Neue Funktionen`n$($Object3.changelog.features.html | ConvertFrom-Html | Get-TextContent)" }
    if ($Object3.changelog.improvements.html) { $ReleaseNotesDE += "Verbesserungen`n$($Object3.changelog.improvements.html | ConvertFrom-Html | Get-TextContent)" }
    if ($Object3.changelog.bugfixes.html) { $ReleaseNotesDE += "Fehlerkorrekturen`n$($Object3.changelog.bugfixes.html | ConvertFrom-Html | Get-TextContent)" }
    # ReleaseNotes (de-DE)
    $Task.CurrentState.Locale += [ordered]@{
      Locale = 'de-DE'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesDE | Join-String -Separator "`n`n" | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
