param($Context)

$Prefix = 'https://cjwdev.com/Software/ServicePermissionsReporter/Download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix
$InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  Installers    = @(
    @{ InstallerIndex = 0; LegacyState = @{ ValidatorField = 'ETag'; InstallerIndex = 0 } }
    @{ InstallerIndex = 1; LegacyState = @{ ValidatorField = 'ETag'; InstallerIndex = 1 } }
  )
  ReadVersion   = {
    param($Path)
    $Extracted = Expand-TempArchive -Path $Path -RelativeFilePath 'ServicePermissionsReporter.exe' -CollisionAction Rename
    try {
      (Get-AdvancedInstallerMsiInfo -Path (Join-Path $Extracted 'ServicePermissionsReporter.exe') -Architecture x64).DisplayVersion
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
  AllowRollback = $true
}
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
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
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
