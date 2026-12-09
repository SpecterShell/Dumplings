param($Context)

$Object1 = Invoke-WebRequest -Uri 'http://www.bookxnote.com/' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('//*[@class="carousel-centered"]/div/p[2]').InnerText,
  'V([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerUrl         = $InstallerUrl1 = $Object1.SelectSingleNode('//*[@class="carousel-centered"]/a[contains(./text(), "Win32")]').Attributes['href'].Value
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = (Split-Path -Path $InstallerUrl1 -Leaf) -creplace '\.zip$', '.exe'
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $InstallerUrl2 = $Object1.SelectSingleNode('//*[@class="carousel-centered"]/a[contains(./text(), "Win64")]').Attributes['href'].Value
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = (Split-Path -Path $InstallerUrl2 -Leaf) -creplace '\.zip$', '.exe'
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
      $Object1.SelectSingleNode('//*[@class="carousel-centered"]/div/p[2]').InnerText,
      '(\d{4}年\d{1,2}月\d{1,2}日)'
    ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # The x86 build may lag behind, so read the readme from the installer that carries this version
    $Installer = $TaskUpdate.CandidateState.Installer.Where({ $_.InstallerUrl.Contains($TaskUpdate.CandidateState.Version) }, 'First')[0]
    if (-not $Installer) { $Installer = $TaskUpdate.CandidateState.Installer[-1] }
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFile2 = $InstallerFile | Expand-TempArchive -CollisionAction Rename | Join-Path -ChildPath $Installer.NestedInstallerFiles[0].RelativeFilePath
    $InstallerFile2Extracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFile2Extracted}" $InstallerFile2 'readme.txt' | Out-Host
    $ReleaseNotesFile = Join-Path $InstallerFile2Extracted 'readme.txt'
    $ReleaseNotesObject = [System.IO.StreamReader]::new($ReleaseNotesFile, [System.Text.Encoding]::GetEncoding('gb18030'))

    while (-not $ReleaseNotesObject.EndOfStream) {
      if ($ReleaseNotesObject.ReadLine().StartsWith("V$($TaskUpdate.CandidateState.Version)")) {
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
          $ReleaseNotesObject.ReadLine(),
          [string[]]@(
            'yyyyMMdd',
            'yyyy-MM-dd'
          ),
          (Get-Culture -Name 'en-US'),
          [System.Globalization.DateTimeStyles]::None
        ).ToString('yyyy-MM-dd')
        break
      }
    }
    if (-not $ReleaseNotesObject.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $ReleaseNotesObject.EndOfStream) {
        $String = $ReleaseNotesObject.ReadLine()
        if ($String -notmatch '^V\d+\.\d+\.\d+\.\d+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  } finally {
    try {
      if ((Test-Path -Path Variable:\ReleaseNotesObject) -and $ReleaseNotesObject) {
        $ReleaseNotesObject.Close()
      }
      Remove-Item -Path $InstallerFile2Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
