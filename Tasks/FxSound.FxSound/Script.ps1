param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/fxsound2/fxsound-app/HEAD/release/updates.txt' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Update.ProductVersion

$Object2 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/fxsound2/fxsound-app/commits?path=release/fxsound_setup.exe'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://raw.githubusercontent.com/fxsound2/fxsound-app/$($Object2[0].sha)/release/fxsound_setup.exe"
}

$Object3 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/fxsound2/fxsound-app/commits?path=release/arm64/fxsound_setup.arm64.exe'

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://raw.githubusercontent.com/fxsound2/fxsound-app/$($Object3[0].sha)/release/arm64/fxsound_setup.arm64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/fxsound2/fxsound-app/HEAD/release/changelog.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      if ($Object2.ReadLine() -match "version $([regex]::Escape($Context.CurrentState.Version))") {
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^version \d+(?:\.\d+)+') {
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
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
