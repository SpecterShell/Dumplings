param($Context)

$Export3DxWare10 = Get-DumplingsTaskExport -From '#3Dconnexion.3DxWare.10' -Key '3DxWare10'

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://3dconnexion.com/us/drivers/' | Join-String -Separator "`n" | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//li[@class="drivers-latest__system" and contains(./div/@class, "drivers-latest__system-icon--windows")]')

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object2.SelectSingleNode('./div[@class="drivers-latest__system-version"]').InnerText.Trim(),
  'Version ([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.SelectSingleNode('./a').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match(
        $Object2.SelectSingleNode('./div[@class="drivers-latest__system-date"]').InnerText,
        '(\d{4}/\d{1,2}/\d{1,2})'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $null
      }

      $ReleaseNotesUrl = $Object1.SelectSingleNode('//section[@data-driver-details="windows"]//div[@class="drivers-system__specifications"]//a[contains(text(), "Release notes")]').Attributes['href'].Value
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl.Replace('/us/', '/')
      }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl.Replace('/us/', '/cn/')
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      if (($null -ne $Export3DxWare10) -and $Export3DxWare10.Contains($Context.CurrentState.Version)) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Export3DxWare10[$Context.CurrentState.Version].ReleaseNotes
        }
        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $Export3DxWare10[$Context.CurrentState.Version].ReleaseNotesCN
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'install.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'install.exe'
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
    # AppsAndFeaturesEntries + ProductCode
    $Context.CurrentState.Installer[0]['AppsAndFeaturesEntries'] = @(
      [ordered]@{
        ProductCode   = $Context.CurrentState.Installer[0]['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromBurn
        UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromBurn
        InstallerType = 'burn'
      }
    )
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message "The WinGet package needs to be updated to the version $($Context.CurrentState.Version.Split('.')[0])"
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}
