param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.atlassian.com/acli/api/v1/version'

# Version
$Context.CurrentState.Version = $Object1.latestVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = "https://acli.atlassian.com/windows/$($Context.CurrentState.Version)/acli_$($Context.CurrentState.Version)_windows_amd64.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "acli_$($Context.CurrentState.Version)_windows_amd64\acli.exe"
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerUrl         = "https://acli.atlassian.com/windows/$($Context.CurrentState.Version)/acli_$($Context.CurrentState.Version)_windows_arm64.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "acli_$($Context.CurrentState.Version)_windows_arm64\acli.exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://developer.atlassian.com/cloud/acli/changelog/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h4[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('./preceding::h2[1]').InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following::div[contains(@class, "ak-renderer-wrapper")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
