param($Context)

$Prefix = 'https://cdn.kde.org/ci-builds/pim/kontact/master/windows/'

$Object1 = Invoke-WebRequest -Uri $Prefix

$InstallerName = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86_64') } catch {} }, 'First')[0].href
$VersionMatches = [regex]::Match($InstallerName, 'master-(?<Build>\d+)')

# Version
$Context.CurrentState.Version = $VersionMatches.Groups['Build'].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $InstallerName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # Documentations
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'Documentations'
      Value = @(
        [ordered]@{
          DocumentLabel = 'Handbook'
          DocumentUrl   = 'https://docs.kde.org/?application=kontact'
        }
      )
    }
    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = '用户指南'
          DocumentUrl   = 'https://docs.kde.org/?application=kontact'
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  # RealVersion
  Import-DumplingsPlugin 'Installer.NSIS'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromNSIS
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
