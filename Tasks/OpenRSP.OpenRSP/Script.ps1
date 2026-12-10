param($Context)

$Prefix = 'https://openrsp.dev/downloads'
$Page = Invoke-WebRequest -Uri $Prefix -UserAgent 'winget-cli'

# Version
$Context.CurrentState.Version = [regex]::Match($Page.Content, 'openrsp-(\d+(?:\.\d+)+-\d+)-windows-setup\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Page.Links.Where({ try { $_.href.Contains("openrsp-$($Context.CurrentState.Version)-windows-setup.exe") } catch {} }, 'First')[0].href
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Built = [regex]::Match($Page.Content, 'compatible\), built (\d{4}-\d{2}-\d{2})').Groups[1].Value
    if (-not [string]::IsNullOrWhiteSpace($Built)) {
      $Update.CandidateState.ReleaseTime = [datetime]::SpecifyKind([datetime]::ParseExact($Built, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture), 'Utc')
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release time for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
