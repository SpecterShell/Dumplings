param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://mediaarea.net/en/MediaInfo/Download/Windows' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = $Object1.SelectSingleNode('//table[contains(@class, "download")]/tbody/tr[./th/abbr/text()="CLI"]/td[1]/a').InnerText -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://mediaarea.net/download/binary/mediainfo/$($Context.CurrentState.Version)/MediaInfo_CLI_$($Context.CurrentState.Version)_Windows_i386.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://mediaarea.net/download/binary/mediainfo/$($Context.CurrentState.Version)/MediaInfo_CLI_$($Context.CurrentState.Version)_Windows_x64.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://mediaarea.net/download/binary/mediainfo/$($Context.CurrentState.Version)/MediaInfo_CLI_$($Context.CurrentState.Version)_Windows_ARM64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/MediaArea/MediaInfo/master/History_CLI.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String.Contains("Version $($Context.CurrentState.Version)")) {
        try {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = [regex]::Match($String, '(\d{4}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
        } catch {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
        }
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^Version [\d\.]+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
