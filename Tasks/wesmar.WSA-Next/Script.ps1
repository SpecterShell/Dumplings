param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = 'https://github.com/wesmar/wsa-next/releases/download/latest/WSA-Next.msi'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msi'
  InstallerUrl  = 'https://github.com/wesmar/wsa-next/releases/download/latest/WSA-Next-arm64.msi'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Hash'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}

if ($Result.NeedsMetadata) {
  try {
    $Release = Invoke-GitHubApi -Uri 'https://api.github.com/repos/wesmar/wsa-next/releases/tags/latest'
    # ReleaseTime
    $Result.CandidateState.ReleaseTime = $Release.assets.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'WSA-Next' }, 'First').created_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $true
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h[1-6]$') {
          $Skip = $Node.InnerText -notmatch '(?i)^\s*(what\s+changed|what.?s\s+new|what\s+is\s+new|new\s+in|changes)\b'
          continue
        }
        if ($Node.InnerText -match '(?i)^\s*(Watch|Video)\s*:') { continue }
        if (-not $Skip) { $Node }
      }

      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Result.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result
