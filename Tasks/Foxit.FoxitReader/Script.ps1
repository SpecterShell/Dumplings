param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.foxit.com/portal/download/getdownloadform.html?retJson=1&platform=Windows&formId=download-reader'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = Join-Uri 'https://cdn01.foxitsoftware.com' $Object1.package_info.down.Replace('_Prom', '')
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Object1.package_info.release, 'MM/dd/yy', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y '-t#' -o"${InstallerFileExtracted}" $InstallerFile '2.msi' '3.msp' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted '2.msi'
  $InstallerFile3 = Join-Path $InstallerFileExtracted '3.msp'
  $Params = @{}
  if (Test-Path -Path $InstallerFile3) { $Params['PatchPath'] = $InstallerFile3 }
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi @Params
  # AppsAndFeaturesEntries + ProductCode
  $TaskUpdate.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $TaskUpdate.CandidateState.Installer[0]['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromMsi @Params
      UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi @Params
      InstallerType = 'wix'
    }
  )
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.foxit.com/pdf-reader/version-history.html' | Read-ResponseContent

    $Object3 = Get-EmbeddedJson -Content ([regex]::Unescape($Object2)) -StartsFrom '{"data":{"items":' | ConvertFrom-Json
    $Release = $Object3.Where({ $_.version -eq "Version $($TaskUpdate.CandidateState.RealVersion)" -and $_.platform -eq 'windows' }, 'First')[0]
    if ($Release) {
      $ReleaseNotes = foreach ($Section in $Release.sections) {
        $Section.title
        foreach ($Item in $Section.items) { "- $($Item.text)" }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes -join "`n"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
