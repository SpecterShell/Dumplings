param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download-center.pcon-solutions.com/index.php?rest_route=/wp/v2/posts/1078'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.title.rendered, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://downloads.pcon-solutions.com/EGR/BatchRenderingService/$($Context.CurrentState.Version)/egr-brs_$($Context.CurrentState.Version)_setup.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://docs.pcon-solutions.com/EGR/BatchRenderingService/$($TaskUpdate.CandidateState.Version)/EGR-BRS_Changelog_EN.pdf"
    }

    # Documentations
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'Documentations'
      Value = @(
        [ordered]@{
          DocumentLabel = 'User Guide'
          DocumentUrl   = "https://docs.pcon-solutions.com/EGR/BatchRenderingService/$($TaskUpdate.CandidateState.Version)/EGR-BRS_QuickManual_EN.pdf"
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
          DocumentUrl   = "https://docs.pcon-solutions.com/EGR/BatchRenderingService/$($TaskUpdate.CandidateState.Version)/EGR-BRS_QuickManual_EN.pdf"
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'pCon.planner-BatchRenderingService_setup.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'pCon.planner-BatchRenderingService_setup.exe'
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile2 -Name 'pCon.planner - Batch Rendering Service.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
