param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://downloads.claude.ai/claude-science/latest/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerType   = 'exe'
  InstallerUrl    = "https://downloads.claude.ai/claude-science/$($Context.CurrentState.Version)/windows-x64.exe"
  InstallerSha256 = $Object1.sha256.'windows-x64'.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  InstallerType   = 'exe'
  InstallerUrl    = "https://downloads.claude.ai/claude-science/$($Context.CurrentState.Version)/windows-arm64.exe"
  InstallerSha256 = $Object1.sha256.'windows-arm64'.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.buildDate.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri 'https://claude.com/docs/claude-science/changelog.md' | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis'
    $ReleaseNotesTitleNode = $Object2.SelectNodes('//p/strong') | Where-Object -FilterScript { $_.InnerText.Trim() -eq $Context.CurrentState.Version } | Select-Object -First 1
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.ParentNode.NextSibling; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'p' -and $Node.SelectSingleNode('./strong') -and $Node.SelectSingleNode('./strong').InnerText -match '^\d+\.\d+\.\d+$') { break }
        if ($Node.Name -eq 'p' -and $Node.InnerText -match '^\s*[A-Z][a-z]+ \d{1,2}, \d{4}\s*$') { continue }
        $Node
      }

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
