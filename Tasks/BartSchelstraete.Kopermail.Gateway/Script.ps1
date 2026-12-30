param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Version = $Release.tag_name -replace '^v'

# Installer
$X64Zip = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 setup zip' -Predicate { $_.name -match '^kopermail-gateway-\d' -and $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name -match 'amd64' -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'exe'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "kopermail-gateway-$Version-windows-amd64-setup.exe"
    }
  )
  InstallerUrl         = $X64Zip.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Zip = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 setup zip' -Predicate { $_.name -match '^kopermail-gateway-\d' -and $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name -match 'arm64' -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'exe'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "kopermail-gateway-$Version-windows-arm64-setup.exe"
    }
  )
  InstallerUrl         = $Arm64Zip.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-GB)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
    }

    # ReleaseNotesUrl (en-GB)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
