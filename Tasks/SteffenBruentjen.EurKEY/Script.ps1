param($Context)

$Prefix = 'https://eurkey.steffen.bruentjen.eu/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}download.html"
$Installer = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href.Contains('windows') -and $_.href -notmatch '-(beta|rc)' } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Installer.outerHTML, 'version (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Prefix $Installer.href
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Installer.href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'eurkey_i386.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'eurkey_i386.msi'
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://eurkey.steffen.bruentjen.eu/changelog.html' | ConvertFrom-Html
    $Object3 = [System.IO.StringReader]::new($Object2.SelectSingleNode('//pre').InnerText)

    while ($Object3.Peek() -ne -1) {
      $String = $Object3.ReadLine()
      if ($String -match "^Version $([regex]::Escape($TaskUpdate.CandidateState.Version))$") {
        $null = $Object3.ReadLine()
        break
      }
    }
    if ($Object3.Peek() -ne -1) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while ($Object3.Peek() -ne -1) {
        $String = $Object3.ReadLine()
        if ($String -notmatch '^Version \d+(\.\d+)+$') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    $Object3.Close()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
