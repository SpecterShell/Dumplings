param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://vulkan.lunarg.com/sdk/files.json').Content | ConvertFrom-Json -AsHashtable
# x64
$VersionX64 = $Object1.windows.Keys[0]
# arm64
$VersionARM64 = $Object1.warm.Keys[0]

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionARM64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://sdk.lunarg.com/sdk/download/$($Context.CurrentState.Version)/windows/$($Object1.windows.Values[0].files.Where({ $_.name -eq 'Runtime' }, 'First')[0].file_name)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://sdk.lunarg.com/sdk/download/$($Context.CurrentState.Version)/warm/$($Object1.warm.Values[0].files.Where({ $_.name -eq 'Runtime' }, 'First')[0].file_name)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://vulkan.lunarg.com/doc/sdk/$($Context.CurrentState.Version)/windows/release_notes.html"
    }

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.windows.Values[0].release_date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
