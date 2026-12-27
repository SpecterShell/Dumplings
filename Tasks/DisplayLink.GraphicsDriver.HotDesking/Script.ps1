param($Context)

$Prefix = 'https://www.synaptics.com'

$Object1 = Invoke-WebRequest -Uri 'https://www.synaptics.com/products/displaylink-graphics/downloads/corporate' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@class="latest-official-drivers" and contains(., "Hot Desking")][1]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.SelectSingleNode('./div[@class="left-driver"]').InnerText, 'Release: ([\d\.]+(?: M\d+)?)').Groups[1].Value

$Object3 = Invoke-WebRequest -Uri "${Prefix}$($Object2.SelectSingleNode('.//a[@class="download-link" and contains(text(), "Download MSI")]').Attributes['href'].Value)" | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = ("${Prefix}$($Object3.SelectSingleNode('//a[@download]').Attributes['href'].Value)" | ConvertTo-UnescapedUri).Replace('exe', 'msi').Replace('EXE', 'MSI')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.SelectSingleNode('.//time').Attributes['datetime'].Value | Get-Date -AsUTC

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = "${Prefix}$($Object2.SelectSingleNode('.//a[@class="release-notes-link"]').Attributes['href'].Value)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'HotDesking - Displaylink\DisplayLink_Win10RS.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'DisplayLink_Win10RS.msi'
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object4 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri $ReleaseNotesUrl).RawContentStream)

    for ($i = 0; $i -lt 2; $i++) {
      while (-not $Object4.EndOfStream) {
        $String = $Object4.ReadLine()
        if ($String.Contains('C. New Features')) {
          $null = $Object4.ReadLine()
          break
        }
      }
    }
    if (-not $Object4.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object4.EndOfStream) {
        $String = $Object4.ReadLine()
        if ($String -notmatch '^D\. ') {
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
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
