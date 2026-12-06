param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/phodal/auto-dev/releases?per_page=30'

$Asset = $Object1 | Select-Object -ExpandProperty 'assets' |
  Where-Object -FilterScript { $_.name.EndsWith('.msi') -and $_.name.StartsWith('AutoDev.Desktop-') } |
  Sort-Object -Property { [version]($_.name -replace '^AutoDev\.Desktop-', '' -replace '\.msi$', '') } -Bottom 1

# Version (each component of a release carries its own version; track the desktop MSI)
$Context.CurrentState.Version = [regex]::Match($Asset.name, '(\d+(?:\.\d+))').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Release = $Object1.Where({ $_.assets.Where({ $_.id -ceq $Asset.id }, 'First').Count -gt 0 }, 'First')[0]

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Release.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
