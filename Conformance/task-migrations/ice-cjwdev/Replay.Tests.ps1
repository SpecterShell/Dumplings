#Requires -Version 7.6
# SPDX-License-Identifier: MIT

BeforeDiscovery {
  $packages = (Import-PowerShellDataFile "$PSScriptRoot/Packages.psd1").Packages
  $cases = foreach ($package in $packages) {
    $scenarios = @('Exact', 'DifferentVersion', 'DifferentProduct')
    if ($package.Format -ceq 'xml') { $scenarios += 'WrongRow' }
    foreach ($scenario in $scenarios) {
      @{ Id = $package.Id; Package = $package; Scenario = $scenario }
    }
  }
}

Describe 'Cjwdev offline Ice manifests' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    $submission = (Get-Command Send-WinGetManifest).Module
    $savedLogin = & $submission { $Script:GitHubTokenUsername }
    $globalNames = 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache', 'LASTEXITCODE'
    $savedGlobals = @{}
    foreach ($name in $globalNames) {
      $variable = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($variable) { $savedGlobals[$name] = $variable.Value }
    }
    # Keep the 7-Zip callback offline even on a host with a real 7z.exe on PATH.
    function 7z.exe { $global:LASTEXITCODE = 0 }
    # Provide a local stub for the opt-in GPL Advanced Installer command so Pester can mock it offline.
    function Get-AdvancedInstallerMsiInfo { param([string]$Path) $null }
  }

  AfterAll {
    & $submission { param($Login) $Script:GitHubTokenUsername = $Login } $savedLogin
    foreach ($name in $globalNames) {
      if ($savedGlobals.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $savedGlobals[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  It '<Id> / <Scenario>' -ForEach $cases {
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    $source = "$root/Tasks/$Id"
    if (!(Test-Path -LiteralPath "$TestDrive/Cjwdev.Changelog")) { Copy-Item -LiteralPath "$root/Tasks/Cjwdev.Changelog" -Destination $TestDrive -Recurse }
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir
    @{ Version = '0.1.0'; Installer = @(); Locale = @() } | ConvertTo-Yaml -OutFile "$dir/State.yaml"
    $Global:DumplingsOutput = "$dir/output"
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      EnableSubmit = $true; Dry = $true; EnableWrite = $true; EnableMessage = $false
      SkipInstallerAnalysis = $true; LocalRepoPath = "$dir/repo"; WinGetOriginRepoOwner = 'offline'
    }

    $architectures = $Package.Count -eq 2 ? @('x86', 'x64') : @('x64')
    $installers = @(foreach ($arch in $architectures) {
        [ordered]@{
          Architecture = $arch; InstallerType = 'zip'; NestedInstallerType = 'msi'
          InstallerUrl = $Package.Installer; InstallerSha256 = 'A' * 64
          NestedInstallerFiles = @(@{ RelativeFilePath = 'FrozenSetup.msi' })
        }
      })
    $locale = [ordered]@{ PackageLocale = 'en-US'; PackageName = $Id; Publisher = 'Cjwdev'; License = 'Proprietary'; ShortDescription = 'Offline fixture.'; ReleaseNotes = 'Stale notes.' }
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Id -PackageVersion '0.1.0' -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    New-WinGetManifestModel -PackageIdentifier $Id -PackageVersion '0.1.0' -ManifestVersion '1.28.0' -InstallerDefaults ([ordered]@{}) -Installers $installers -DefaultLocalization $locale |
      ConvertTo-WinGetManifestYaml | Add-WinGetLocalManifests -PackageIdentifier $Id -Path $leaf | Out-Null

    $version = $Package.Version
    $adjacent = "${version}9"
    $expectedNotes = "Frozen notes for $Id $version."
    $product = if ($Scenario -ceq 'DifferentProduct') { "Other $($Package.Product)" } else { $Package.Product }
    $content = if ($Package.Format -ceq 'txt') {
      @($product; "Version $adjacent"; "`tAdjacent notes."
        if ($Scenario -cne 'DifferentVersion') { "Version $version"; "`t$expectedNotes" }
        'Version 0.1.0'; "`tOlder notes.") -join "`r`n"
    } else {
      $feedVersion = if ($Scenario -ceq 'DifferentVersion') { "$adjacent.0" } else { "$version.0" }
      $features = if ($Package.Format -ceq 'flat') {
        "<string>$expectedNotes</string>"
      } else {
        "<NewFeature><Version>$adjacent.0</Version><Details>Adjacent notes.</Details></NewFeature>"
        if ($Scenario -cne 'WrongRow') { "<NewFeature><Version>$version.0</Version><Details>$expectedNotes</Details></NewFeature>" }
      }
      "<UpdateInformation><ProductName>$product</ProductName><VersionString>$feedVersion</VersionString><NewFeatures>$($features -join '')</NewFeatures></UpdateInformation>"
    }
    $modified = 'Thu, 15 Jan 2026 12:00:00 GMT'
    $payload = "Frozen installer for $Id $version"
    Mock Invoke-WebRequest {
      if ($Uri.AbsoluteUri -cne $Package.Page) { throw "Unexpected discovery request: $Uri" }
      @{ Links = @(@{ href = $Package.Installer }) }
    }
    Mock Invoke-WebRequest -ModuleName TaskIce {
      if ($Uri.AbsoluteUri -cne $Package.Feed -or $Package.Format -cne 'txt') { throw "Unexpected text feed: $Uri" }
      @{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($content)) }
    }
    Mock Invoke-RestMethod -ModuleName TaskIce {
      if ($Uri.AbsoluteUri -cne $Package.Feed -or $Package.Format -ceq 'txt') { throw "Unexpected XML feed: $Uri" }
      [xml]$content
    }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      if ($Uri.AbsoluteUri -cne $Package.Installer) { throw "Unexpected installer probe: $Uri" }
      @{ StatusCode = 200; RequestUri = $Uri.AbsoluteUri; Headers = @{ ETag = '"frozen"'; 'Last-Modified' = $modified; 'Content-Length' = [string]$payload.Length } }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      if ($Uri.AbsoluteUri -cne $Package.Installer) { throw "Unexpected installer download: $Uri" }
      [IO.File]::WriteAllText($DestinationPath, $payload)
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = "Last-Modified: $modified" }
    }
    Mock New-TempFile -ModuleName InstallerTracking { Join-Path $Global:DumplingsCache ([guid]::NewGuid().ToString()) }
    Mock Expand-TempArchive { (New-Item -ItemType Directory "$dir/cache/$([guid]::NewGuid())").FullName }
    Mock New-TempFolder { (New-Item -ItemType Directory "$dir/cache/$([guid]::NewGuid())").FullName }
    Mock Get-AdvancedInstallerMsiInfo { @{ DisplayVersion = $version } }
    Mock Read-ProductVersionFromMsi { $version }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature { @{ Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' } }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Unexpected remote repository lookup' }
    Mock Invoke-GitHubApi -ModuleName WinGetSubmission { throw 'Unexpected GitHub request' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Expected the tracked installer file to be reused.' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { @{ Headers = @{ 'Last-Modified' = @($modified) } } }

    $before = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' -Recurse | Get-FileHash)
    $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Id; Path = $dir }
    try { & $task.ScriptPath -Context $task }
    finally { $task.ArtifactOwner.Dispose() }

    Should -Invoke Invoke-HttpInstallerDownload -ModuleName InstallerTracking -Times 1 -Exactly
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Times 0 -Exactly
    Should -Invoke Invoke-WebRequest -ModuleName TaskIce -Times ([int]($Package.Format -ceq 'txt')) -Exactly
    Should -Invoke Invoke-RestMethod -ModuleName TaskIce -Times ([int]($Package.Format -cne 'txt')) -Exactly
    $task.PendingTaskUpdate.Outcome | Should -BeExactly 'Updated'
    $task.IceSnapshot.Target.SourceVersion | Should -BeExactly $version
    $task.IceSnapshot.MissingFields | Should -Be @(if ($Scenario -cne 'Exact') { 'ReleaseNotes' })
    $task.SourceInputCursor | Should -BeNullOrEmpty
    $after = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' -Recurse | Where-Object FullName -NotLike "$dir*output*" | Get-FileHash)
    Compare-Object $before $after -Property Path, Hash | Should -BeNullOrEmpty

    $dry = "$Global:DumplingsOutput/WinGet/$Id/$version"
    $model = Read-WinGetLocalManifests -PackageIdentifier $Id -Path $dry | ConvertFrom-WinGetManifestYaml
    $model.PackageVersion | Should -BeExactly $version
    $model.Installers.Architecture | Should -Be $architectures
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($payload)))
    foreach ($installer in $model.Installers) {
      $installer.InstallerUrl | Should -BeExactly $Package.Installer
      $installer.InstallerSha256 | Should -BeExactly $hash
      $installer.NestedInstallerFiles[0].RelativeFilePath | Should -BeExactly 'FrozenSetup.msi'
      ([datetime]$installer.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-01-15'
    }
    if ($Scenario -cne 'Exact') {
      $model.DefaultLocalization.ReleaseNotes | Should -BeNullOrEmpty
      return
    }
    $model.DefaultLocalization.ReleaseNotes | Should -BeExactly $expectedNotes

    $dataPath = "$dir/Data.yaml"
    @{ PendingMetadata = @(@{
          SnapshotId = 1; Target = $task.IceSnapshot.Target; Lookup = $task.IceSnapshot.Lookup
          PendingFields = @('ReleaseNotes'); RemainingRuns = 2; Values = @{}; LastRunId = 'previous'
        }) 
    } | ConvertTo-Yaml -OutFile $dataPath
    $dataHash = (Get-FileHash -LiteralPath $dataPath).Hash
    Mock Submit-DumplingsIceMetadata -ModuleName WinGetSubmission {
      if (!$Global:DumplingsPreference.Dry) { throw 'Pending delivery is not dry.' }
      'DryRun'
    }
    $retry = New-DumplingsPackageTaskContext -Properties @{ Name = $Id; Path = $dir }
    try { Invoke-DumplingsTaskIce -Context $retry -RunId 'dry-retry' }
    finally { $retry.ArtifactOwner.Dispose() }
    Should -Invoke Submit-DumplingsIceMetadata -ModuleName WinGetSubmission -Times 1 -Exactly -ParameterFilter {
      $Item.Target.PackageIdentifier -ceq $Id -and $Item.Target.PackageVersion -ceq $version -and
      $Item.Target.PackageLocale -ceq 'en-US' -and $Values.Count -eq 1 -and $Values.ReleaseNotes -ceq $expectedNotes
    }
    Should -Invoke Invoke-HttpInstallerDownload -ModuleName InstallerTracking -Times 1 -Exactly
    (Get-FileHash -LiteralPath $dataPath).Hash | Should -BeExactly $dataHash
  }
}
