#Requires -Version 7.6
# SPDX-License-Identifier: MIT

param ([string]$Stage)

if (!$Stage) {
  Describe 'Standalone WinGet publication stage' -Tag Offline -Skip:(-not $IsWindows) {
    It 'runs the publication and submission-plan contracts after relocation' {
      $Repo = (Get-Item -LiteralPath "$PSScriptRoot/../..").FullName
      $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" `
        -Destination (Join-Path $TestDrive 'built') -Plugin WinGet.Publication, WinGet.Repository.Local -IncludeCore
      $Relocated = Join-Path $TestDrive 'relocated publication stage'
      [IO.Directory]::Move($Built.FullName, $Relocated)

      # The stage loads managed MSI assemblies that Windows holds until the process exits.
      $Output = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
        param ($Tests, $Relocated, $SuiteRoot)
        $ErrorActionPreference = 'Stop'
        $null = & "$Relocated/Import-Plugins.ps1" -Runtime
        $Config = New-PesterConfiguration
        $Config.Run.Container = @(
          New-PesterContainer -Path $Tests -Data @{ Stage = $Relocated }
          New-PesterContainer -Path "$SuiteRoot/WinGetPublication.WaveC.Tests.ps1"
        )
        $Config.Run.PassThru = $true
        $Config.TestResult.Enabled = $false
        $Result = Invoke-Pester -Configuration $Config
        if ($Result.Result -ne 'Passed' -or $Result.Containers.Count -ne 2 -or $Result.SkippedCount -or @($Result.Containers | Where-Object { !$_.PassedCount }).Count) { exit 1 }
        if (Get-Module -All -Name PackageModule, InstallerParsers, WinGetSubmission) { throw 'A checkout or legacy submission module was loaded in the standalone stage.' }
      } -args $PSCommandPath, $Relocated, "$Repo/Modules/Dumplings.Plugins/Tests/WinGet" 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    }
  }
  return
}

Describe 'WinGet publication in the isolated stage' -Tag Offline {
  It 'exposes publication and repository commands from the relocated stage without legacy submission' {
    (Get-Command Invoke-WinGetManifestPublication -ErrorAction Stop).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Publication/WinGet.Publication.psm1')
    (Get-Command Remove-WinGetGitHubManifests -ErrorAction Stop).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Repository/Libraries/WinGet/WinGetGitHubRepo.psm1')
    (Get-Command New-WinGetSubmissionPlan -ErrorAction Stop).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Publication/Libraries/WinGetPublicationPolicy.psm1')
    Get-Module -All -Name PackageModule, InstallerParsers, WinGetSubmission | Should -BeNullOrEmpty

    $Plan = New-WinGetSubmissionPlan -PackageIdentifier 'Contoso.Staged' -TargetVersion '2.0.0' -PublishedVersions @('1.0.0') -RemoveVersions @('1.0.0')
    $Plan.Actions.Count | Should -Be 1
    $Plan.Actions[0].Shape | Should -BeExactly 'AddAndRemove'
    $Plan.Actions[0].RemoveVersion | Should -BeExactly '1.0.0'
  }

  It 'infers removal of a prior version reusing the same installer URL via the offline publication writer' {
    $RepoRoot = Join-Path $TestDrive 'offline-removal-repo'
    $PackageId = 'Contoso.ReusedUrl'
    $SharedUrl = 'https://downloads.example.invalid/contoso/latest-setup.exe'
    $Leaf = Get-WinGetLocalPackagePath -PackageIdentifier $PackageId -PackageVersion '1.0.0' -RootPath (Join-Path $RepoRoot 'manifests')
    $null = New-Item -ItemType Directory -Path $Leaf -Force
    $Identity = [ordered]@{ PackageIdentifier = $PackageId; PackageVersion = '1.0.0'; ManifestVersion = '1.28.0' }
    ($Identity + @{ ManifestType = 'version'; DefaultLocale = 'en-US' }) | ConvertTo-Yaml -OutFile (Join-Path $Leaf "$PackageId.yaml")
    ($Identity + @{ ManifestType = 'installer'; Installers = @([ordered]@{ Architecture = 'x64'; InstallerType = 'portable'; InstallerUrl = $SharedUrl; InstallerSha256 = 'A' * 64 }) }) |
      ConvertTo-Yaml -OutFile (Join-Path $Leaf "$PackageId.installer.yaml")
    ($Identity + @{ ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'Contoso'; PackageName = 'Reused'; License = 'MIT'; ShortDescription = 'Offline reuse fixture.' }) |
      ConvertTo-Yaml -OutFile (Join-Path $Leaf "$PackageId.locale.en-US.yaml")

    $Cached = Join-Path $TestDrive 'reused-installer.exe'
    [IO.File]::WriteAllBytes($Cached, [byte[]](1, 2, 3, 4))
    $Task = [pscustomobject]@{
      Name           = $PackageId
      Config         = @{ WinGetIdentifier = $PackageId }
      CurrentState   = @{ Version = '2.0.0'; Installer = @([ordered]@{ Architecture = 'x64'; InstallerType = 'portable'; InstallerUrl = $SharedUrl }); Locale = @() }
      InstallerFiles = @{ $SharedUrl = $Cached }
    }
    $ConformanceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $Pub = & (Join-Path $ConformanceRoot 'task-migrations/New-OfflineLocalPublication.ps1') -RepoPath $RepoRoot
    $OutDir = Join-Path $TestDrive 'out-reused'
    $Receipt = Invoke-WinGetManifestPublication -Publication $Pub -Task $Task -Dry -OutputPath $OutDir -SkipInstallerAnalysis -Logger { param($m, $l) }
    $Receipt.Status | Should -BeExactly 'Planned'
    $Receipt.ActionShape | Should -BeExactly 'AddAndRemove'
    $Receipt.Deletions.Count | Should -Be 3
    ($Receipt.Deletions -join ',') | Should -Match '1\.0\.0/Contoso\.ReusedUrl\.yaml'
  }
}
