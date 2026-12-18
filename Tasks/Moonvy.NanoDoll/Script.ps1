param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://release.moonvy.dev/nanodoll-windows-amd64/release.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$InstallerFile = $Object1.files.Where({ $_.EndsWith('.exe') }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "$($Object1.downloads.mian.TrimEnd('/'))/$InstallerFile" | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    if (-not [string]::IsNullOrWhiteSpace($Object1.desc) -and $Object1.desc -notmatch '^\s*-?\s*进行了一些改进[。.]?\s*$') {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Object1.desc | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release notes for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
