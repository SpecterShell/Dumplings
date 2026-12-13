param($Context)

# Gerdr versions the Windows App independently of the tag: desktop/package-win.sh only reruns when
# tools/shell-id.sh changes, and release.yml otherwise re-attaches the previous
# Gerdr-<version>-windows-x64-setup.exe byte for byte, so release v0.2.85 still carries
# Gerdr-0.2.56-windows-x64-setup.exe. The App version is the one in the asset name, release.yml proves
# refs/tags/v<that version> exists, and that release is what publishes it, so read it instead of the newest tag.
$Latest = Invoke-DumplingsTaskSource

$CarriedAsset = @($Latest.assets | Where-Object { $_.name.EndsWith('.exe') -and $_.name.Contains('windows') -and $_.name.Contains('x64') -and $_.name -match 'Gerdr' -and $_.name -match 'setup' -and $_.name -notmatch 'portable|update|delta' })
if ($CarriedAsset.Count -ne 1) { throw 'Expected one Gerdr Windows x64 setup asset on the latest release.' }
$AppVersion = [regex]::Match($CarriedAsset[0].name, 'Gerdr-(\d+\.\d+\.\d+)-').Groups[1].Value
if ([string]::IsNullOrEmpty($AppVersion)) { throw "No version token in the Gerdr Windows setup asset name $($CarriedAsset[0].name)." }

$Release = Invoke-GitHubApi -Uri "https://api.github.com/repos/gerdr-dev/gerdr/releases/tags/v$AppVersion"

# Version
$Context.CurrentState.Version = $AppVersion

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('windows') -and $_.name.Contains('x64') -and $_.name -match 'Gerdr' -and $_.name -match 'setup' -and $_.name -notmatch 'portable|update|delta' } -Label 'Windows x64 Electron NSIS installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body) -and $Release.body.Trim().Replace('*', '') -notmatch '^Full Changelog:\s+https://github\.com/\S+$') {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $Update.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
