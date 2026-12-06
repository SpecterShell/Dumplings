param($Context)

# The following locales can't be matched by WinGet properly and thus are omitted: ach (Acholi/Acoli), cak (Kaqchikel), ia (Interlingua), lij (Ligurian), sc (Sardinian), sco (Scots), son (Songhai), szl (Silesian), trs (Triqui)
$Locales = @('af', 'an', 'ar', 'ast', 'az', 'be', 'bg', 'bn', 'br', 'bs', 'ca-valencia', 'ca', 'cs', 'cy', 'da', 'de', 'dsb', 'el', 'en-CA', 'en-GB', 'en-US', 'eo', 'es-AR', 'es-CL', 'es-ES', 'es-MX', 'et', 'eu', 'fa', 'ff', 'fi', 'fr', 'fur', 'fy-NL', 'ga-IE', 'gd', 'gl', 'gn', 'gu-IN', 'he', 'hi-IN', 'hr', 'hsb', 'hu', 'hy-AM', 'id', 'is', 'it', 'ja', 'ka', 'kab', 'kk', 'km', 'kn', 'ko', 'lt', 'lv', 'mk', 'mr', 'ms', 'multi', 'my', 'nb-NO', 'ne-NP', 'nl', 'nn-NO', 'oc', 'pa-IN', 'pl', 'pt-BR', 'pt-PT', 'rm', 'ro', 'ru', 'sat', 'si', 'sk', 'sl', 'sq', 'sr', 'sv-SE', 'ta', 'te', 'tg', 'th', 'tl', 'tr', 'uk', 'ur', 'uz', 'vi', 'xh', 'zh-CN', 'zh-TW')
$ArchMap = [ordered]@{
  x86   = 'win32'
  x64   = 'win64'
  arm64 = 'win64-aarch64'
}
$Prefix = 'https://download-installer.cdn.mozilla.net/pub/firefox/releases/'

$Object1 = Invoke-RestMethod -Uri 'https://product-details.mozilla.org/1.0/firefox_versions.json'

# Version
$Context.CurrentState.Version = $Version = $Object1.FIREFOX_ESR.Replace('esr', '')

$Object2 = [ordered]@{}
Invoke-RestMethod -Uri "${Prefix}${Version}esr/SHA256SUMS" | Split-LineEndings |
  Where-Object -FilterScript { $_ -match '(win32|win64|win64-aarch64)/' -and $_ -match '\.(exe|msix)$' -and -not $_.Contains('Firefox Installer') } |
  ForEach-Object -Process {
    $Entries = $_.Split('  ')
    $Object2[$Entries[1]] = $Entries[0].ToUpper()
  }

# Installer
foreach ($Arch in $ArchMap.GetEnumerator()) {
  # $Context.CurrentState.Installer += [ordered]@{
  #   Architecture    = $Arch.Key
  #   InstallerType   = 'exe'
  #   InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/en-US/Firefox Setup ${Version}esr.exe"
  #   InstallerSha256 = $Object2["$($Arch.Value)/en-US/Firefox Setup ${Version}esr.exe"]
  #   ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) en-US)"
  # }
  switch ($Locales) {
    # # en-US is the default locale of the manifests but not listed at the beginning of the list. Add en-US locale explicitly and skip it in this process
    # 'en-US' { continue }
    # MSIX installers (ARM64 not available)
    'multi' {
      $Context.CurrentState.Installer += [ordered]@{
        Architecture  = $Arch.Key
        InstallerType = 'msix'
        InstallerUrl  = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.msix"
      }
      continue
    }
    # Handle special language cases
    # Asturian (Spain)
    'ast' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'ast-ES'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Azerbaijani (Cyrillic and Latin)
    'az' {
      # $Context.CurrentState.Installer += [ordered]@{
      #   InstallerLocale = 'az-Cyrl'
      #   Architecture    = $Arch.Key
      #   InstallerType   = 'exe'
      #   InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
      #   InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
      #   ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      # }
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'az-Latn'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Breton (France)
    'br' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'br-FR'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Catalan (Spain, Valencian)
    'ca-valencia' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'ca-ES-VALENCIA'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Fulah (Adlam and Latin)
    'ff' {
      # $Context.CurrentState.Installer += [ordered]@{
      #   InstallerLocale = 'ff-Adlm'
      #   Architecture    = $Arch.Key
      #   InstallerType   = 'exe'
      #   InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
      #   InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
      #   ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      # }
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'ff-Latn'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Friulian (Italy)
    'fur' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'fur-IT'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Scottish Gaelic (United Kingdom)
    'gd' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'gd-GB'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Kabyle (Algeria)
    'kab' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'kab-DZ'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Occitan (France)
    'oc' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'oc-FR'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Santali (Ol Chiki)
    'sat' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'sat-Olck'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Serbian (Cyrillic and Latin)
    'sr' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'sr-Cyrl'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      # $Context.CurrentState.Installer += [ordered]@{
      #   InstallerLocale = 'sr-Latn'
      #   Architecture    = $Arch.Key
      #   InstallerType   = 'exe'
      #   InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
      #   InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
      #   ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      # }
      continue
    }
    # Tajik (Tajikistan)
    'tg' {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'tg-TJ'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    # Uzbek (Cyrillic and Latin)
    'uz' {
      # $Context.CurrentState.Installer += [ordered]@{
      #   InstallerLocale = 'uz-Cyrl'
      #   Architecture    = $Arch.Key
      #   InstallerType   = 'exe'
      #   InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
      #   InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
      #   ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      # }
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = 'uz-Latn'
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
    default {
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = $_
        Architecture    = $Arch.Key
        InstallerType   = 'exe'
        InstallerUrl    = "${Prefix}${Version}esr/$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"
        InstallerSha256 = $Object2["$($Arch.Value)/${_}/Firefox Setup ${Version}esr.exe"]
        ProductCode     = "Mozilla Firefox ${Version} ESR ($($Arch.Key) ${_})"
      }
      continue
    }
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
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
    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # Remove MDN link (not clickable nor viewable in plain text)
    if ($MDNNode = $Object3.SelectSingleNode('//*[@id="note-mdn"]')) { $MDNNode.Remove() }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = @($Object3.SelectSingleNode('//*[contains(@class, "fl-c-release-summary-details")]'), $Object3.SelectSingleNode('//*[contains(@class, "fl-c-release-notes-content")]')) | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
