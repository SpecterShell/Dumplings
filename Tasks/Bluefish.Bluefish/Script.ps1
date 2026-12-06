param($Context)

$Prefix = 'https://www.bennewitz.com/bluefish/stable/binaries/windows_x64/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}?C=N;O=D;V=1;P=*.exe;F=0"

$InstallerName = $Object1.Links | Select-Object -ExpandProperty 'href' -ErrorAction SilentlyContinue | ConvertTo-UnescapedUri | Where-Object -FilterScript { $_ -match '^Bluefish (\d+(?:\.\d+)+) Setup\.exe$' } | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = Join-Uri $Prefix $InstallerName
  InstallationMetadata = [ordered]@{
    DefaultInstallLocation = '%ProgramFiles(x86)%\Bluefish'
    Files                  = @(
      [ordered]@{
        RelativeFilePath = 'bluefish.exe'
      }
    )
  }
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'bluefish.exe' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'bluefish.exe'
  # InstallationMetadata > Files > FileSha256
  $Context.CurrentState.Installer.ForEach({ $_.InstallationMetadata.Files[0]['FileSha256'] = (Get-FileHash -Path $InstallerFile2 -Algorithm SHA256).Hash })
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://bluefish.openoffice.nl/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h3[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
