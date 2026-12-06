param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.argyllcms.com/'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Current Version (\d+(?:\.\d+)+)').Groups[1].Value

$Object2 = Invoke-WebRequest -Uri 'https://www.argyllcms.com/downloadwin.html'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object2.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains($Context.CurrentState.Version) -and $_.href.Contains('win32') -and -not $_.href.Contains('llvm') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains($Context.CurrentState.Version) -and $_.href.Contains('win64') -and -not $_.href.Contains('llvm') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains($Context.CurrentState.Version) -and $_.href.Contains('win_arm64') -and -not $_.href.Contains('llvm') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.argyllcms.com/doc/ChangesSummary.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h1[contains(text(), 'V$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match(
          $ReleaseNotesTitleNode.InnerText,
          '(\d{1,2}(?:st|nd|rd|th)\s+[a-zA-Z]+\s+\d{4})'
        ).Groups[1].Value,
        [string[]]@(
          "d'st' MMM yyyy", "d'st' MMMM yyyy",
          "d'nd' MMM yyyy", "d'nd' MMMM yyyy",
          "d'rd' MMM yyyy", "d'rd' MMMM yyyy",
          "d'th' MMM yyyy", "d'th' MMMM yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h1'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $Context.CurrentState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    # NestedInstallerFiles
    $Installer['NestedInstallerFiles'] = @(7z.exe l -ba -slt $InstallerFile '*\bin\*.exe' | Where-Object -FilterScript { $_ -match '^Path = ' } | ForEach-Object -Process { [ordered]@{ RelativeFilePath = [regex]::Match($_, '^Path = (.+)').Groups[1].Value } })
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
