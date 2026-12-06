param($Context)

$Query = @'
{
  availableProductSoftwareByPid(pid: "{pid}", releaseChannel:"marketing") {
    version
    publishDate
    releaseNotes(refresh: true) {
      header
      body
    }
    productBuild {
      archiveUrl
    }
  }
}
'@

# x64
$Object1 = Invoke-RestMethod -Uri 'https://api.silica-prod01.io.lens.poly.com/graphql' -Method Post -Body (
  @{ query = $Query.Replace('{pid}', 'lens-desktop-windows') } | ConvertTo-Json -Compress
) -ContentType 'application/json'
$VersionX64 = $Object1.data.availableProductSoftwareByPid.version
# arm64
$Object2 = Invoke-RestMethod -Uri 'https://api.silica-prod01.io.lens.poly.com/graphql' -Method Post -Body (
  @{ query = $Query.Replace('{pid}', 'lens-desktop-windows-arm') } | ConvertTo-Json -Compress
) -ContentType 'application/json'
$VersionARM64 = $Object2.data.availableProductSoftwareByPid.version

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $VersionX64, arm64: $VersionARM64"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.data.availableProductSoftwareByPid.productBuild.archiveUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.data.availableProductSoftwareByPid.productBuild.archiveUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.availableProductSoftwareByPid.publishDate.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri 'https://info.lens.poly.com/lens-dt-rn/atom.xml'

    $ReleaseNotesObject = $Object2.Where({ $_.title.'#cdata-section'.Contains($Context.CurrentState.Version.Split('.')[0..2] -join '.') }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].content.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
