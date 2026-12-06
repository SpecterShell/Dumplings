param($Context)

$Prefix = 'https://cjwdev.com/Software/AccountReset/Download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  Installers  = @(
    @{ InstallerIndex = 0; LegacyState = @{ ValidatorField = 'ETag'; InstallerIndex = 0 } }
    @{ InstallerIndex = 1; LegacyState = @{ ValidatorField = 'ETag'; InstallerIndex = 1 } }
  )
  ReadVersion = {
    param($Path, $Installer)
    $Extracted = Expand-TempArchive -Path $Path -RelativeFilePath 'AccountResetInstaller.exe' -CollisionAction Rename
    try {
      (Get-AdvancedInstallerMsiInfo -Path (Join-Path $Extracted 'AccountResetInstaller.exe') -Architecture $Installer.Architecture).DisplayVersion
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata) {
  $Candidate = $Result.CandidateState
  Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Candidate.Version
    SourceVersion     = $Candidate.Version
    PackageLocale     = $Context.Config.Ice.Locale
  } -Lookup @{}
  if ('ReleaseNotes' -cin $Context.IceSnapshot.MissingFields) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Candidate.Version)"
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
