param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://gwc.eset.com/v1/product/4').Content | ConvertFrom-Json -AsHashtable
# x64
$Object2 = $Object1.files.installer.Values.Where({ $_.installer_type -eq 11 -and $_.av_remover -eq 'No' -and $_.url.Contains('nt64') }, 'First')[0]
# arm64
$Object3 = $Object1.files.installer.Values.Where({ $_.installer_type -eq 11 -and $_.av_remover -eq 'No' -and $_.url.Contains('arm64') }, 'First')[0]

if ($Object2.full_version -ne $Object3.full_version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object2.full_version), arm64: $($Object3.full_version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.full_version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.url.Replace('/latest/', "/v$($Context.CurrentState.Version.Split('.')[0])/$($Context.CurrentState.Version)/")
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object3.url.Replace('/latest/', "/v$($Context.CurrentState.Version.Split('.')[0])/$($Context.CurrentState.Version)/")
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # PrivacyUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'PrivacyUrl'
      Value  = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/privacy_policy.html"
    }
    # LicenseUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'LicenseUrl'
      Value  = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/eula.html"
    }
    # CopyrightUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'CopyrightUrl'
      Value  = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/eula.html"
    }
    # Agreements (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'Agreements'
      Value  = @(
        [ordered]@{
          AgreementLabel = 'End User License Agreement'
          AgreementUrl   = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/eula.html"
        }
      )
    }
    # Documentations (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = 'Documentation'
          DocumentUrl   = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/"
        }
      )
    }
    # PrivacyUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'PrivacyUrl'
      Value  = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/privacy_policy.html"
    }
    # LicenseUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'LicenseUrl'
      Value  = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/eula.html"
    }
    # CopyrightUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'CopyrightUrl'
      Value  = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/eula.html"
    }
    # Agreements (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Agreements'
      Value  = @(
        [ordered]@{
          AgreementLabel = '最终用户许可协议 (EULA)'
          AgreementUrl   = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/eula.html"
        }
      )
    }
    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = 'Documentation'
          DocumentUrl   = "https://help.eset.com/eav/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/"
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotesObject = $Object1.changelogs.Where({ $_.product_id -eq 4 }, 'First')[0].changelogs.'en_US' | ConvertFrom-Html
    $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("//h3[contains(text(), '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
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

  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd '-t#' -o"${InstallerFileExtracted}" $InstallerFile '*.msi' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted '*.msi' | Get-Item -Force | Select-Object -First 1
    # ProductCode
    Import-DumplingsPlugin 'Installer.MSI'
    $Installer['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromMsi
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
