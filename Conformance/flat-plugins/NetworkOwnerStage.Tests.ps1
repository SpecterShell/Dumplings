#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param([string]$BaselineStage)

Describe 'Relocated Network, Credentials and Validation owners' -Tag Offline {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Ids = @('Credentials.Token', 'Network.GitHub', 'Network.InstallerTracking', 'Network.SourceIdentity', 'Network.Web', 'Validation.Repository')
    $Build = & "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin $Ids -IncludeCore -Destination "$TestDrive/assembled services"
    $Relocated = Join-Path $TestDrive 'relocated services'
    Move-Item -LiteralPath $Build.FullName -Destination $Relocated
    Import-Module "$Relocated/PluginLayout.psm1"
    $Layout = Read-DumplingsPluginStore -Path $Relocated

    $TreeRepo = Join-Path $TestDrive 'validation.git'
    $BlobFile = Join-Path $TestDrive 'fixture bytes.txt'
    [IO.File]::WriteAllText($BlobFile, 'offline fixture')
    $BeforeTree, $AfterTree = & {
      $PSNativeCommandUseErrorActionPreference = $true
      git init --bare --quiet $TreeRepo
      git "--git-dir=$TreeRepo" write-tree
      $blob = git "--git-dir=$TreeRepo" hash-object -w -- $BlobFile
      git "--git-dir=$TreeRepo" update-index --add --cacheinfo "100644,$blob,manifests/a/Acme/Tool/1.0/Acme.Tool.yaml"
      git "--git-dir=$TreeRepo" write-tree
    }

    function Get-StaticServiceOutput ([string]$StagePath) {
      $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
        param($StagePath, $Root, $TreeRepo, $BeforeTree, $AfterTree, $BlobFile)
        $ErrorActionPreference = 'Stop'
        $WarningPreference = 'SilentlyContinue'
        Set-Location ([IO.Path]::GetTempPath())
        if ($StagePath) {
          $null = if (Test-Path -LiteralPath "$StagePath/Core") { & "$StagePath/Import-Plugins.ps1" -Runtime }
          else { & "$StagePath/Import-Plugins.ps1" }
          if (Get-Module -All -Name PackageModule, WinGetSubmission) { throw 'The service stage loaded an unrelated module.' }
        } else {
          Import-Module "$Root/Core/Libraries/PluginRuntime.psm1"
          . "$Root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Credentials.Token, Network.GitHub, Network.InstallerTracking, Network.SourceIdentity, Network.Web, Validation.Repository
        }

        $FixtureUri = 'https://api.github.com.example.invalid/repos/example/tool/releases/latest'
        try {
          $null = Invoke-GitHubApi -Uri $FixtureUri -Token 'offline-fixture' -Proxy 'http://127.0.0.1:1'
          throw 'Unapproved GitHub origin unexpectedly accepted.'
        } catch {
          if ($_.Exception.Message -notlike '*Refusing to send GitHub credentials*') { throw }
          $GitHubResult = $_.Exception.Message
        }
        $Definition = New-DumplingsTokenCredentialDefinition
        $Definition.Config = @{ Backend = 'Anonymous' }
        $Runtime = Start-DumplingsPluginRuntime -Plugin $Definition
        try {
          $Credential = $Runtime.Registry.Resolve('credential.token', 'Credentials.Token')
          $IsAnonymous = $null -eq $Credential.GetToken()
        } finally { $Runtime.Dispose() }
        try { $null = $Credential.GetToken(); throw 'The runtime did not dispose the credential.' }
        catch { if ($_.Exception.Message -notlike '*disposed*') { throw } }

        $base = 'https://github.com/example/tool/releases/download/v1/'
        $url = Join-Uri $base 'setup.exe'
        [ordered]@{
          GitHubOrigin        = $GitHubResult
          TrackingStamp       = Get-InstallerTrackingFileIdentity -Path $BlobFile
          SignatureVariant    = Get-InstallerSignatureVariantKey -Installer @{ Architecture = 'x64'; InstallerType = 'exe'; Scope = 'user' }
          SourceIdentity      = Get-InstallerSourceIdentity $url
          Web                 = $url
          AnonymousCredential = $IsAnonymous
          RepositoryChange    = Get-WinGetRepositoryChange $TreeRepo $BeforeTree $AfterTree
        } | ConvertTo-Json -Depth 10 -Compress -WarningAction Stop
      } -args $StagePath, $Root, $TreeRepo, $BeforeTree, $AfterTree, $BlobFile 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output -join "`n"
    }
  }

  It 'keeps declared install dependencies and preserves owner files' {
    $Layout.Plugins['Network.InstallerTracking'].Requires | Should -Be @('Data.Conversion', 'Data.Versioning', 'Installer.Toolkit', 'WinGet.Download')
    $Layout.Plugins['Credentials.Token'].Requires | Should -BeNullOrEmpty
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$Root/Modules/Dumplings.Plugins" -Stage $Relocated -Plugin $Ids
    foreach ($Id in $Ids) {
      Test-Path -LiteralPath "$Relocated/Plugins/$Id/LICENSE" | Should -BeTrue
      Test-Path -LiteralPath "$Relocated/Plugins/$Id/NOTICE" | Should -BeTrue
    }
    Test-Path -LiteralPath "$Relocated/Plugins/Network.InstallerTracking/Libraries/Infrastructure/FileSystem.psm1" | Should -BeFalse
    (Get-FileHash -LiteralPath "$Relocated/Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1").Hash |
      Should -BeExactly (Get-FileHash -LiteralPath "$Root/Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1").Hash
  }

  It 'matches checkout and the trusted before stage, when supplied, without network or commits' {
    $Actual = Get-StaticServiceOutput $Relocated
    $Node = [Text.Json.Nodes.JsonNode]::Parse($Actual)
    [Text.Json.Nodes.JsonNode]::DeepEquals($Node, [Text.Json.Nodes.JsonNode]::Parse((Get-StaticServiceOutput ''))) | Should -BeTrue
    if ($BaselineStage) {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Node, [Text.Json.Nodes.JsonNode]::Parse((Get-StaticServiceOutput $BaselineStage))) | Should -BeTrue
    }
    $Result = $Actual | ConvertFrom-Json
    $Result.AnonymousCredential | Should -BeTrue
    $Result.SourceIdentity | Should -BeExactly 'github.com/example/tool'
    $Result.RepositoryChange.IsValid | Should -BeTrue
    $Result.RepositoryChange.Versions.Action | Should -BeExactly 'Add'
  }
}
