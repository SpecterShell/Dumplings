param($Context)

# x64
$Object1 = Invoke-RestMethod -Uri 'https://releases.diabrowser.com/windows/release/Dia.x64.appinstaller'
# arm64
$Object2 = Invoke-RestMethod -Uri 'https://releases.diabrowser.com/windows/release/Dia.arm64.appinstaller'

if ($Object1.AppInstaller.Version -ne $Object2.AppInstaller.Version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object1.AppInstaller.Version), arm64: $($Object2.AppInstaller.Version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = $Object1.AppInstaller.MainPackage.Uri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = $Object2.AppInstaller.MainPackage.Uri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # The Windows changelog embeds its entries as JSON in the Next.js __NEXT_DATA__ script
    $Object3 = Invoke-WebRequest -Uri 'https://www.diabrowser.com/changelog/windows' | ConvertFrom-Html
    $Object4 = $Object3.SelectSingleNode('//script[@id="__NEXT_DATA__"]').InnerHtml | ConvertFrom-Json
    $TargetMajorMinor = $TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.'
    $Object5 = $Object4.props.pageProps.releases.Where({
      $_.platforms.PSObject.Properties['windows'] -and
      $_.platforms.windows -and
      -not [string]::IsNullOrWhiteSpace($_.platforms.windows.version) -and
      (($_.platforms.windows.version.Split('.')[0..1] -join '.') -eq $TargetMajorMinor)
    }, 'First')
    if ($Object5) {
      $ReleaseEntry = $Object5[0]
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ReleaseEntry.date | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = @($ReleaseEntry.platforms.windows.intro.text, $ReleaseEntry.platforms.windows.items.ForEach({ "$($_.title)`n$($_.body.text)" })) | Join-String -Separator "`n`n" | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
