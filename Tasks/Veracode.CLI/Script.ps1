param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://tools.veracode.com/veracode-cli/LATEST_VERSION' | Read-ResponseContent

# Version
$Context.CurrentState.Version = $Object1.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://tools.veracode.com/veracode-cli/veracode_v$($Context.CurrentState.Version)_windows_386.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "veracode-cli_$($Context.CurrentState.Version)_windows_386\veracode.exe" })
  InstallerUrl         = "https://tools.veracode.com/veracode-cli/veracode-cli_$($Context.CurrentState.Version)_windows_386.zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "veracode-cli_$($Context.CurrentState.Version)_windows_x86\veracode.exe" })
  InstallerUrl         = "https://tools.veracode.com/veracode-cli/veracode-cli_$($Context.CurrentState.Version)_windows_x86.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://docs.veracode.com/updates/r/Veracode_CLI_Updates'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h3[contains(., '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }

      if ($ReleaseTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./preceding-sibling::h2[1]')) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseTimeNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
      }

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notmatch '^h\d$'; $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
