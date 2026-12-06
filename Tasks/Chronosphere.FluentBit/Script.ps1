param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/fluent/fluent-bit/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://packages.fluentbit.io/windows/fluent-bit-$($Context.CurrentState.Version)-win32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://packages.fluentbit.io/windows/fluent-bit-$($Context.CurrentState.Version)-win64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://packages.fluentbit.io/windows/fluent-bit-$($Context.CurrentState.Version)-winarm64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "fluent-bit-$($Context.CurrentState.Version)-win32\bin\fluent-bit.exe" })
  InstallerUrl         = "https://packages.fluentbit.io/windows/fluent-bit-$($Context.CurrentState.Version)-win32.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "fluent-bit-$($Context.CurrentState.Version)-win64\bin\fluent-bit.exe" })
  InstallerUrl         = "https://packages.fluentbit.io/windows/fluent-bit-$($Context.CurrentState.Version)-win64.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "fluent-bit-$($Context.CurrentState.Version)-winarm64\bin\fluent-bit.exe" })
  InstallerUrl         = "https://packages.fluentbit.io/windows/fluent-bit-$($Context.CurrentState.Version)-winarm64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
