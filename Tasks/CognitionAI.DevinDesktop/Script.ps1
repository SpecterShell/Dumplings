param($Context)

# x64 User
$Object1 = Invoke-RestMethod -Uri "https://windsurf-stable.codeium.com/api/update/win32-x64-user/stable?v=$($Context.Status.Contains('New') ? '3.0.12' : $Context.LastState.Version)"
# x64 Machine
$Object2 = Invoke-RestMethod -Uri "https://windsurf-stable.codeium.com/api/update/win32-x64/stable?v=$($Context.Status.Contains('New') ? '3.0.12' : $Context.LastState.Version)"
# arm64 User
$Object3 = Invoke-RestMethod -Uri "https://windsurf-stable.codeium.com/api/update/win32-arm64-user/stable?v=$($Context.Status.Contains('New') ? '3.0.12' : $Context.LastState.Version)"
# arm64 Machine
$Object4 = Invoke-RestMethod -Uri "https://windsurf-stable.codeium.com/api/update/win32-arm64/stable?v=$($Context.Status.Contains('New') ? '3.0.12' : $Context.LastState.Version)"

if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.productVersion } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 user: $($Object1.productVersion), x64 machine: $($Object2.productVersion), arm64 user: $($Object3.productVersion), arm64 machine: $($Object4.productVersion)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.windsurfVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  Scope           = 'user'
  InstallerUrl    = $Object1.url
  InstallerSha256 = $Object1.sha256hash.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  Scope           = 'machine'
  InstallerUrl    = $Object2.url
  InstallerSha256 = $Object2.sha256hash.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  Scope           = 'user'
  InstallerUrl    = $Object3.url
  InstallerSha256 = $Object3.sha256hash.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  Scope           = 'machine'
  InstallerUrl    = $Object4.url
  InstallerSha256 = $Object4.sha256hash.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://docs.devin.ai/desktop/changelog' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[@id='v$($TaskUpdate.CandidateState.Version.Replace('.', '-'))']")
    if ($ReleaseNotesNode) {
      # Remove "Download" accordion
      foreach ($Node in @($Object2.SelectNodes('//summary[contains(., "Download ")]'))) { $Node.Remove() }

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[@data-component-part="update-content"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
