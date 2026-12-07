param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://gwc.eset.com/v1/product/22').Content | ConvertFrom-Json -AsHashtable
# x86
# $Object2 = $Object1.files.installer.Values.Where({ $_.installer_type -eq 1 -and $_.av_remover -eq 'No' -and $_.url.Contains('nt32') }, 'First')[0]
# x64
$Object3 = $Object1.files.installer.Values.Where({ $_.installer_type -eq 1 -and $_.av_remover -eq 'No' -and $_.url.Contains('nt64') }, 'First')[0]
# arm64
$Object4 = $Object1.files.installer.Values.Where({ $_.installer_type -eq 1 -and $_.av_remover -eq 'No' -and $_.url.Contains('arm64') }, 'First')[0]

# if (@(@($Object2, $Object3, $Object4) | Sort-Object -Property { $_.full_version } -Unique).Count -gt 1) {
if ($Object3.full_version -ne $Object4.full_version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object2.full_version), x64: $($Object3.full_version), arm64: $($Object4.full_version)"
  return
}

# Version
$Context.CurrentState.Version = $Object3.full_version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object2.url -replace '(/v\d+)?/latest/', "/v$($Context.CurrentState.Version.Split('.')[0])/$($Context.CurrentState.Version)/"
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object3.url -replace '(/v\d+)?/latest/', "/v$($Context.CurrentState.Version.Split('.')[0])/$($Context.CurrentState.Version)/"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object4.url -replace '(/v\d+)?/latest/', "/v$($Context.CurrentState.Version.Split('.')[0])/$($Context.CurrentState.Version)/"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # PrivacyUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'PrivacyUrl'
      Value  = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/privacy_policy.html"
    }
    # LicenseUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'LicenseUrl'
      Value  = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/eula.html"
    }
    # CopyrightUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'CopyrightUrl'
      Value  = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/eula.html"
    }
    # Documentations (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = 'Documentation'
          DocumentUrl   = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/en-US/"
        }
      )
    }
    # PrivacyUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'PrivacyUrl'
      Value  = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/privacy_policy.html"
    }
    # LicenseUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'LicenseUrl'
      Value  = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/eula.html"
    }
    # CopyrightUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'CopyrightUrl'
      Value  = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/eula.html"
    }
    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = 'Documentation'
          DocumentUrl   = "https://help.eset.com/ees/$($TaskUpdate.CandidateState.Version.Split('.')[0])/zh-CN/"
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotesObject = $Object1.changelogs.Where({ $_.product_id -eq 22 }, 'First')[0].changelogs.'en_US' | ConvertFrom-Html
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
