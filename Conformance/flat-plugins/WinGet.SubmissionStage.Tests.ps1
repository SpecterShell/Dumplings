#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([string]$Stage)

if (!$Stage) {
  Describe 'Standalone WinGet submission failure policy' -Tag Offline -Skip:(-not $IsWindows) {
    It 'runs the submission and pending PR contracts after relocation' {
      $Repo = (Get-Item -LiteralPath "$PSScriptRoot/../..").FullName
      $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" `
        -Destination (Join-Path $TestDrive 'built') -Plugin WinGet.Submission
      $Relocated = Join-Path $TestDrive 'relocated submission stage'
      [IO.Directory]::Move($Built.FullName, $Relocated)

      # The stage loads managed MSI assemblies that Windows holds until the process exits.
      $Output = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
        param ($Tests, $Relocated, $SuiteRoot)
        $ErrorActionPreference = 'Stop'
        $null = & "$Relocated/Import-Plugins.ps1"
        $Config = New-PesterConfiguration
        $Config.Run.Container = @(
          New-PesterContainer -Path $Tests -Data @{ Stage = $Relocated }
          New-PesterContainer -Path "$SuiteRoot/WinGetSubmission.Tests.ps1", "$SuiteRoot/WinGetPendingPackage.Tests.ps1" -Data @{ PluginStage = $Relocated }
        )
        $Config.Run.PassThru = $true
        $Config.TestResult.Enabled = $false
        $Result = Invoke-Pester -Configuration $Config
        if ($Result.Result -ne 'Passed' -or $Result.Containers.Count -ne 3 -or $Result.SkippedCount -or @($Result.Containers | Where-Object { !$_.PassedCount }).Count) { exit 1 }
        if (Get-Module -All -Name PackageModule, InstallerParsers) { throw 'A checkout bootstrap was loaded in the standalone stage.' }
      } -args $PSCommandPath, $Relocated, "$Repo/Modules/Dumplings.Plugins/Tests/WinGet" 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    }
  }
  return
}

Describe 'WinGet submission in the isolated stage' -Tag Offline {
  It 'preserves the new-version commit and warns when inferred removal fails' {
    $Removal = Get-Command Invoke-WinGetSubmissionManifestRemoval -ErrorAction Stop
    $Removal.Module.Path | Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Submission/Libraries/WinGet/WinGetSubmission.psm1')
    (Get-Command Remove-WinGetGitHubManifests).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Repository/Libraries/WinGet/WinGetGitHubRepo.psm1')
    Get-Module -All -Name PackageModule, InstallerParsers | Should -BeNullOrEmpty

    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Unexpected GitHub transport in the offline stage.' }
    Mock Remove-WinGetGitHubManifests -ModuleName WinGetSubmission { throw 'fixture tree rejected deletion' }

    $Logs = [Collections.Generic.List[object]]::new()
    $Arguments = @{
      Logger = { param($Message, $Level) $Logs.Add(@{ Message = $Message; Level = $Level }) }.GetNewClosure()
      PackageIdentifier = 'Contoso.Staged'; PackageVersion = '1.0'; RepoOwner = 'offline'; RepoName = 'winget-pkgs'
      RepoBranch = 'test-branch'; RepoSha = 'a' * 40; RootPath = 'manifests'; CommitMessage = 'Remove old version'
    }
    $Result = & $Removal @Arguments -WarnOnFailure

    $Result.Succeeded | Should -BeFalse
    $Result.CommitSha | Should -BeExactly $Arguments.RepoSha
    $Result.ErrorMessage | Should -BeExactly 'fixture tree rejected deletion'
    $Logs | Should -HaveCount 1
    $Logs[0].Level | Should -BeExactly 'Warning'
    $Logs[0].Message | Should -BeExactly 'Failed to remove the manifests of version 1.0: fixture tree rejected deletion. Continuing with the new-version commit only.'
    Should -Invoke Remove-WinGetGitHubManifests -ModuleName WinGetSubmission -Exactly -Times 1 -ParameterFilter {
      $PackageIdentifier -ceq 'Contoso.Staged' -and $PackageVersion -ceq '1.0' -and
      $RepoBranch -ceq 'test-branch' -and $RepoSha -ceq ('a' * 40)
    }
    Should -Invoke Invoke-GitHubApi -ModuleName WinGetGitHubRepo -Exactly -Times 0
  }
}
