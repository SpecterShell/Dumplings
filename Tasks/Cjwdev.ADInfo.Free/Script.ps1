param($Context)

$Prefix = 'https://cjwdev.com/Software/ADReportingTool/Download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
}

$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag'; InstallerIndex = 0 }
  ReadVersion   = {
    param($Path)
    $Extracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${Extracted}" $Path 'AdInfoInstaller.msi' | Out-Host
      if ($LASTEXITCODE -ne 0) { throw "7-Zip extraction failed with exit code $LASTEXITCODE" }
      Join-Path $Extracted 'AdInfoInstaller.msi' | Read-ProductVersionFromMsi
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
