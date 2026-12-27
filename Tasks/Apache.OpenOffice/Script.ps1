param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$DownloadInfo = Use-PlaywrightPage -Stealth -Headless {
  param($Page)

  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.openoffice.org/download/index.html'
  Invoke-PlaywrightJavaScript -Page $Page -Expression @'
() => ({
  Prefix2: DL.ASF_DIST,
  Lang: DL.REL_FULL_LANG,
  Version: DL.VERSION,
  Build: DL.BUILD,
  ReleaseDate: DL.REL_DATE,
  ReleaseNotesUrl: l10n[`dl_rel_notes_aoo${DL.VERSION.replaceAll('.', '')}_link`]
})
'@
}

$Prefix2 = $DownloadInfo.Prefix2
$Lang = $DownloadInfo.Lang

# Version
$Version = $DownloadInfo.Version
$Build = $DownloadInfo.Build
$Context.CurrentState.Version = [regex]::Replace($Version, '(\d+)\.(\d+)\.(\d+)', '$1.$2$3') + '.' + $Build

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerUrl       = "${Prefix2}${Version}/binaries/en-US/Apache_OpenOffice_${Version}_Win_x86_install_en-US.exe"
#   InstallerSha256Url = "${Prefix2}${Version}/binaries/en-US/Apache_OpenOffice_${Version}_Win_x86_install_en-US.exe.sha256"
# }
switch ($Lang) {
  # # en-US is the default locale of the manifests but not listed at the beginning of the list. Add en-US locale explicitly and skip it in this process
  # 'en-US' { continue }
  # The language-only locales gd and sr are not supported by WinGet client
  'ast' {
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale    = 'ast-ES'
      InstallerUrl       = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe"
      InstallerSha256Url = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe.sha256"
    }
    continue
  }
  'gd' {
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale    = 'gd-GB'
      InstallerUrl       = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe"
      InstallerSha256Url = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe.sha256"
    }
    continue
  }
  'sr' {
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale    = 'sr-Cyrl'
      InstallerUrl       = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe"
      InstallerSha256Url = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe.sha256"
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale    = 'sr-Latn'
      InstallerUrl       = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe"
      InstallerSha256Url = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe.sha256"
    }
    continue
  }
  Default {
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale    = $_
      InstallerUrl       = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe"
      InstallerSha256Url = "${Prefix2}${Version}/binaries/${_}/Apache_OpenOffice_${Version}_Win_x86_install_${_}.exe.sha256"
    }
    continue
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $DownloadInfo.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $DownloadInfo.ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $TaskUpdate.CandidateState.Installer | ForEach-Object -Process {
    $_.InstallerSha256 = (Invoke-RestMethod -Uri $_.InstallerSha256Url).Split()[0].ToUpper()
    $_.Remove('InstallerSha256Url')
  }

  try {
    $Object1 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object1.SelectSingleNode('//div[@id="main-content"]/h2[contains(@id, "GeneralRemarks")]')
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
