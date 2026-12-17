param($Context)

# Unrecognized locales for WinGet: cak (Kaqchikel)
$Locales = @('en-US', 'af', 'ar', 'ast', 'be', 'bg', 'br', 'ca', 'cak', 'cs', 'cy', 'da', 'de', 'dsb', 'el', 'en-CA', 'en-GB', 'es-AR', 'es-ES', 'es-MX', 'et', 'eu', 'fi', 'fr', 'fy-NL', 'ga-IE', 'gd', 'gl', 'he', 'hr', 'hsb', 'hu', 'hy-AM', 'id', 'is', 'it', 'ja', 'ka', 'kab', 'kk', 'ko', 'lt', 'lv', 'ms', 'nb-NO', 'nl', 'nn-NO', 'pa-IN', 'pl', 'pt-BR', 'pt-PT', 'rm', 'ro', 'ru', 'sk', 'sl', 'sq', 'sr', 'sv-SE', 'th', 'tr', 'uk', 'uz', 'vi', 'zh-CN', 'zh-TW', 'multi')
$ArchMap = [ordered]@{
  x86   = 'win32'
  x64   = 'win64'
  arm64 = 'win64-aarch64'
}
$Prefix = 'https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/'

$Object1 = Invoke-RestMethod -Uri 'https://product-details.mozilla.org/1.0/thunderbird_versions.json'

# Version
$OriginalVersion = [string]::IsNullOrWhiteSpace($Object1.THUNDERBIRD_ESR_NEXT) ? $Object1.THUNDERBIRD_ESR : $Object1.THUNDERBIRD_ESR_NEXT
$Context.CurrentState.Version = $ShortVersion = $OriginalVersion.Replace('esr', '')

$Object2 = [ordered]@{}
Invoke-RestMethod -Uri "${Prefix}${OriginalVersion}/SHA256SUMS" | Split-LineEndings |
  Where-Object -FilterScript { $_ -match '(win32|win64|win64-aarch64)/' -and $_ -match '\.(exe|msix)$' -and -not $_.Contains('Thunderbird Installer') } |
  ForEach-Object -Process {
    $Entries = $_.Split('  ')
    $Object2[$Entries[1]] = $Entries[0].ToUpper()
  }

# Installer
foreach ($Locale in @('en-US')) {
  foreach ($Arch in @('x86', 'x64')) {
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      Architecture           = $Arch
      InstallerType          = 'nullsoft'
      InstallerUrl           = "${Prefix}${OriginalVersion}/$($ArchMap[$Arch])/${Locale}/Thunderbird Setup ${OriginalVersion}.exe"
      InstallerSha256        = $Object2["$($ArchMap[$Arch])/${Locale}/Thunderbird Setup ${OriginalVersion}.exe"]
      ProductCode            = "Mozilla Thunderbird ${ShortVersion} (${Arch} ${Locale})"
      AppsAndFeaturesEntries = @(
        [ordered]@{
          DisplayName = "Mozilla Thunderbird (${Arch} ${Locale})"
        }
      )
    }
  }
}

$FanoutUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($FanoutUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl = "https://www.thunderbird.net/thunderbird/${OriginalVersion}/releasenotes/"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Object3 = Invoke-RestMethod -Uri 'https://product-details.mozilla.org/1.0/thunderbird.json'

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object3.releases."thunderbird-${OriginalVersion}".date | Get-Date -Format 'yyyy-MM-dd'

    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Object4 = curl -fsSLA $DumplingsInternetExplorerUserAgent $ReleaseNotesUrl | Join-String -Separator "`n" | ConvertFrom-Html

      # Remove headers
      $Object4.SelectNodes('//section[contains(./div/@class, "release-notes-container")]//div[@class="see-all-releases"]').ForEach({ $_.Remove() })

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4.SelectSingleNode('//section[contains(./div/@class, "release-notes-container")]') | Get-TextContent | Format-Text
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context

    $ToWrite = (Request-DumplingsClaim -Namespace 'task.mozilla' -Key 'write-slot' -Owner $Context.Name).Acquired

    if ($ToWrite) {
      Write-DumplingsTaskState -Context $Context
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Another task is submitting manifests for this publisher'
      return
    }
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    $Context.MessageEnabled = $false
  }
  'Updated' {
    $WinGetIdentifierPrefix = $Context.Config.WinGetIdentifier

    Use-Mutex -Name 'DumplingsSubmitLockMozilla' -TimeoutMilliseconds 10800000 -ScriptBlock {
      foreach ($Locale in $Locales) {
        $Context.CurrentState.Installer = @()

        if ($Locale -eq 'multi') {
          $TargetIdentifier = "${WinGetIdentifierPrefix}.MSIX"

          foreach ($Arch in @('x86', 'x64')) {
            # Installer
            $Context.CurrentState.Installer += [ordered]@{
              Architecture  = $Arch
              InstallerType = 'msix'
              InstallerUrl  = "${Prefix}${OriginalVersion}/$($ArchMap[$Arch])/${Locale}/Thunderbird Setup ${OriginalVersion}.msix"
            }
          }
        } else {
          if ($Locale -eq 'en-US') {
            $TargetIdentifier = $WinGetIdentifierPrefix
          } else {
            $TargetIdentifier = "${WinGetIdentifierPrefix}.${Locale}"
          }

          foreach ($Arch in @('x86', 'x64')) {
            # Installer
            $Context.CurrentState.Installer += [ordered]@{
              Architecture           = $Arch
              InstallerType          = 'nullsoft'
              InstallerUrl           = "${Prefix}${OriginalVersion}/$($ArchMap[$Arch])/${Locale}/Thunderbird Setup ${OriginalVersion}.exe"
              InstallerSha256        = $Object2["$($ArchMap[$Arch])/${Locale}/Thunderbird Setup ${OriginalVersion}.exe"]
              ProductCode            = "Mozilla Thunderbird ${ShortVersion} (${Arch} ${Locale})"
              AppsAndFeaturesEntries = @(
                [ordered]@{
                  DisplayName = "Mozilla Thunderbird (${Arch} ${Locale})"
                }
              )
            }
          }
        }

        $SubmissionOptions = [ordered]@{ WinGetIdentifier = $TargetIdentifier }
        if ($Locale -ne 'multi') {
          $SubmissionOptions['WinGetInstallerAcquisitionPolicy'] = 'CachedOnly'
        }
        try {
          Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
        } catch {
          Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
        }

        Start-Sleep -Seconds 60
      }

    }
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
}
