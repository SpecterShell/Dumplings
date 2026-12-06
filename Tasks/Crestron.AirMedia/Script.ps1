param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://crestronairmedia.blob.core.windows.net/blob/packages/win/released/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = "https://www.crestron.com/software_files_public/am-100/airmedia_windows_$($Context.CurrentState.Version)_deployable.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://www.crestron.com/software_files_public/am-100/airmedia_windows_$($Context.CurrentState.Version).msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = "https://www.crestron.com/software_files_public/am-100/airmedia_windows_$($Context.CurrentState.Version)_unified.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://www.crestron.com/release_notes/airmedia_windows_installer_$($Context.CurrentState.Version)_release_notes.pdf"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
