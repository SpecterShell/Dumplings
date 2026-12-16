param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Version = $Release.tag_name -replace '^v'
$Context.CurrentState.Version = $Version
$EscapedVersion = [regex]::Escape($Version)

# Installer
$X64Assets = @($Release.assets | Where-Object { $_.name -cmatch "^kopermail-gateway-${EscapedVersion}-windows-amd64-setup\.zip$" })
if ($X64Assets.Count -ne 1) {
  throw "Expected one x64 Windows ZIP installer, found $($X64Assets.Count)."
}

$Arm64Assets = @($Release.assets | Where-Object { $_.name -cmatch "^kopermail-gateway-${EscapedVersion}-windows-arm64-setup\.zip$" })
if ($Arm64Assets.Count -ne 1) {
  throw "Expected one arm64 Windows ZIP installer, found $($Arm64Assets.Count)."
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'exe'
  Scope                = 'user'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "kopermail-gateway-${Version}-windows-amd64-setup.exe"
    }
  )
  InstallerUrl         = $X64Assets[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'exe'
  Scope                = 'user'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "kopermail-gateway-${Version}-windows-arm64-setup.exe"
    }
  )
  InstallerUrl         = $Arm64Assets[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Notes = $Document | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($Notes)) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Update
