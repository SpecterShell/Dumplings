param($Context)

# Unrecognized locales by WinGet: ach (Acholi/Acoli), cak (Kaqchikel), ia (Interlingua), lij (Ligurian), sc (Sardinian), sco (Scots), son (Songhai), szl (Silesian), trs (Triqui)
$Locales = @('en-US', 'ach', 'af', 'an', 'ar', 'ast', 'az', 'be', 'bg', 'bn', 'br', 'bs', 'ca-valencia', 'ca', 'cak', 'cs', 'cy', 'da', 'de', 'dsb', 'el', 'en-CA', 'en-GB', 'eo', 'es-AR', 'es-CL', 'es-ES', 'es-MX', 'et', 'eu', 'fa', 'ff', 'fi', 'fr', 'fur', 'fy-NL', 'ga-IE', 'gd', 'gl', 'gn', 'gu-IN', 'he', 'hi-IN', 'hr', 'hsb', 'hu', 'hy-AM', 'ia', 'id', 'is', 'it', 'ja', 'ka', 'kab', 'kk', 'km', 'kn', 'ko', 'lij', 'lt', 'lv', 'mk', 'mr', 'ms', 'my', 'nb-NO', 'ne-NP', 'nl', 'nn-NO', 'oc', 'pa-IN', 'pl', 'pt-BR', 'pt-PT', 'rm', 'ro', 'ru', 'sc', 'sco', 'si', 'sk', 'sl', 'son', 'sq', 'sr', 'sv-SE', 'szl', 'ta', 'te', 'tg', 'th', 'tl', 'tr', 'trs', 'uk', 'ur', 'uz', 'vi', 'xh', 'zh-CN', 'zh-TW', 'multi')
$ArchMap = [ordered]@{
  x86   = 'win32'
  x64   = 'win64'
  arm64 = 'win64-aarch64'
}
$Prefix = 'https://download-installer.cdn.mozilla.net/pub/firefox/releases/'

$Object1 = Invoke-RestMethod -Uri 'https://product-details.mozilla.org/1.0/firefox_versions.json'

# Version
$OriginalVersion = [string]::IsNullOrWhiteSpace($Object1.FIREFOX_ESR_NEXT) ? $Object1.FIREFOX_ESR : $Object1.FIREFOX_ESR_NEXT
$MajorVersion = [int]$OriginalVersion.Split('.')[0]
$Context.CurrentState.Version = $ShortVersion = $OriginalVersion.Replace('esr', '')

$Object2 = [ordered]@{}
Invoke-RestMethod -Uri "${Prefix}${OriginalVersion}/SHA256SUMS" | Split-LineEndings |
  Where-Object -FilterScript { $_ -match '(win32|win64|win64-aarch64)/' -and $_ -match '\.(exe|msix)$' -and -not $_.Contains('Firefox Installer') } |
  ForEach-Object -Process {
    $Entries = $_.Split('  ')
    $Object2[$Entries[1]] = $Entries[0].ToUpper()
  }

# Installer
foreach ($Locale in @('en-US')) {
  foreach ($Arch in @('x86', 'x64', 'arm64')) {
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      Architecture    = $Arch
      InstallerType   = 'nullsoft'
      InstallerUrl    = "${Prefix}${OriginalVersion}/$($ArchMap[$Arch])/${Locale}/Firefox Setup ${OriginalVersion}.exe"
      InstallerSha256 = $Object2["$($ArchMap[$Arch])/${Locale}/Firefox Setup ${OriginalVersion}.exe"]
      ProductCode     = $MajorVersion -ge 148 ? 'Mozilla Firefox ESR' : "Mozilla Firefox ${ShortVersion} ESR (${Arch} ${Locale})"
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
        Value = $null
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = "https://www.firefox.com/en-US/firefox/${ShortVersion}/releasenotes/"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Object3 = Invoke-RestMethod -Uri 'https://product-details.mozilla.org/1.0/firefox.json'

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object3.releases."firefox-${OriginalVersion}".date | Get-Date -Format 'yyyy-MM-dd'

    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      # Remove MDN link (not clickable nor viewable in plain text)
      if ($MDNNode = $Object4.SelectSingleNode('//*[@id="note-mdn"]')) { $MDNNode.Remove() }

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = @($Object4.SelectSingleNode('//*[contains(@class, "fl-c-release-summary-details")]'), $Object4.SelectSingleNode('//*[contains(@class, "fl-c-release-notes-content")]')) | Get-TextContent | Format-Text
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

          foreach ($Arch in @('x86', 'x64', 'arm64')) {
            # Installer
            $Context.CurrentState.Installer += [ordered]@{
              Architecture  = $Arch
              InstallerType = 'msix'
              InstallerUrl  = "${Prefix}${OriginalVersion}/$($ArchMap[$Arch])/${Locale}/Firefox Setup ${OriginalVersion}.msix"
            }
          }
        } else {
          if ($Locale -eq 'en-US') {
            $TargetIdentifier = $WinGetIdentifierPrefix
          } else {
            $TargetIdentifier = "${WinGetIdentifierPrefix}.${Locale}"
          }

          foreach ($Arch in @('x86', 'x64', 'arm64')) {
            # Installer
            $Context.CurrentState.Installer += [ordered]@{
              Architecture    = $Arch
              InstallerType   = 'nullsoft'
              InstallerUrl    = "${Prefix}${OriginalVersion}/$($ArchMap[$Arch])/${Locale}/Firefox Setup ${OriginalVersion}.exe"
              InstallerSha256 = $Object2["$($ArchMap[$Arch])/${Locale}/Firefox Setup ${OriginalVersion}.exe"]
              ProductCode     = $MajorVersion -ge 148 ? 'Mozilla Firefox ESR' : "Mozilla Firefox ${ShortVersion} ESR (${Arch} ${Locale})"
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
