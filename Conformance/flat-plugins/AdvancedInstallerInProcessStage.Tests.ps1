#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'Cjwdev', Justification = 'Pester shares BeforeAll data with It blocks.')]
param()

Describe 'Opt-in in-process Advanced Installer' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    . (Join-Path $Root 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $HostStage = (& $Build -Destination (Join-Path $TestDrive 'host stage') -Plugin Installer.AdvancedInstaller -IncludeCore).FullName
    $External = & $Build -Destination (Join-Path $TestDrive 'external stage') -Plugin Installer.AdvancedInstaller.InProcess
    $Relocated = Join-Path $TestDrive 'relocated external'
    Move-Item -LiteralPath $External.FullName -Destination $Relocated
    $Plugin = Join-Path $Relocated 'Plugins/Installer.AdvancedInstaller.InProcess'
    $Manifest = Join-Path $Plugin 'Installer.AdvancedInstaller.InProcess.psd1'
    $Preset = Join-Path $TestDrive 'advanced-installer.yaml'
    Set-Content -LiteralPath $Preset -Value @'
Version: 1
Instances:
  msi-service: { Plugin: Installer.AdvancedInstaller }
  advanced: { Plugin: advanced-installer, Bind: { advanced-installer-msi: msi-service } }
'@
    $ProcessLimit = Join-Path $PSScriptRoot 'Support/ChildProcessLimit.cs'
    $Cases = (Get-Content -LiteralPath (Join-Path $PSScriptRoot '../installer/cases.v1.json') -Raw | ConvertFrom-Json -AsHashtable).fixtures
    $Cjwdev = $Cases | Where-Object id -EQ 'cjwdev'
    $Marker = Join-Path $TestDrive 'marker.exe'
    [IO.File]::WriteAllBytes($Marker, [Convert]::FromHexString(($Cases | Where-Object id -EQ 'marker-without-catalog').input.hex))

    function Invoke-AdvancedInstallerProof ([string]$Fixture, [string]$WorkName, [switch]$Nested, [switch]$ReadArchiveMsi) {
      $Scratch = (New-Item -ItemType Directory -Path (Join-Path $TestDrive $WorkName)).FullName
      Push-Location -LiteralPath $Scratch
      try {
        $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
          param($Stage, $Fixture, $Scratch, $Nested, $ReadArchiveMsi, $Marker, $PluginRoot, $Preset, $ProcessLimit)
          $ErrorActionPreference = 'Stop'
          Set-Variable -Name DumplingsCache -Scope Global -Value $Scratch
          # Keep native relative paths and PowerShell's provider location in the test drive.
          [Environment]::CurrentDirectory = $Scratch
          Add-Type -Path $ProcessLimit
          [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
          $Families = @(& "$Stage/Import-Plugins.ps1" -Plugin Installer.MSI -Runtime)
          if ($Families.Id -contains 'advanced-installer' -or (Get-EnabledInstallerFamilyRegistry).Plugins.Count -or (Get-Module Installer.AdvancedInstaller.InProcess)) {
            throw 'The host registered Advanced Installer without a preset.'
          }
          $MsiService = & "$Stage/Plugins/Installer.AdvancedInstaller/Runtime.ps1"
          $MsiService.Id = 'Installer.AdvancedInstaller'
          $Catalog = @($MsiService; New-InstallerFamilyPluginDefinition -Path "$PluginRoot/Installer.AdvancedInstaller.InProcess/Installer.AdvancedInstaller.InProcess.psd1")
          Enable-InstallerParserPreset -Path $Preset -Catalog $Catalog
          try {
            $Registry = Get-EnabledInstallerFamilyRegistry
            $Reply = @{
              Detect  = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Family 'Advanced Installer' -Operation Detect
              Auto    = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation Detect
              Inspect = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Family AdvancedInstaller -Operation Inspect
              Marker  = Invoke-InstallerFamilyOperation $Marker -Registry $Registry -Family AdvancedInstaller -Operation Detect
            }
            $Format = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation FormatInfo
            if ($Format.Applicability -cne 'match' -or $Format.DiagnosticKind -or !$Format.Result) { throw 'FormatInfo did not return native evidence.' }
            $Reply.FormatInfo = $Format.Result
            if ('Dumplings.AdvancedInstaller.SevenZipArchive' -as [type]) { throw 'Outer probes or inspection loaded the nested decoder.' }
            if ($ReadArchiveMsi -eq 'True') {
              $Reply.ArchiveMsi = (Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation Selected-Msi -Options @{ Architecture = 'x64' }).Result
              if (!$Reply.ArchiveMsi -or (Test-Path -LiteralPath $Reply.ArchiveMsi.Path)) { throw 'Expected detached MSI evidence from the nested archive.' }
            }
            if ($Nested -eq 'True') {
              $Reply.Selected = @{}
              $Reply.Expansion = @{}
              foreach ($Arch in 'x86', 'x64') {
                $Msi = (Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation Selected-Msi -Options @{ Architecture = $Arch }).Result
                if (!$Msi -or (Test-Path -LiteralPath $Msi.Path)) { throw "Expected detached $Arch MSI evidence and temporary file cleanup." }
                $Msi.Path = $null
                $Reply.Selected[$Arch] = $Msi
                $Destination = "./payloads $Arch"
                $null = New-Item -ItemType Directory -Path $Destination
                $Existing = Join-Path $Destination $Msi.SelectedMsiPath
                Set-Content -LiteralPath $Existing -Value 'existing output' -NoNewline
                $Options = @{ Name = $Msi.SelectedMsiPath; DestinationPath = $Destination }
                $Result = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation Expand -Options $Options
                if ($Result.Result -cne (Convert-Path -LiteralPath $Destination)) { throw 'The expander ignored the caller destination.' }
                if ((Get-Content -LiteralPath $Existing -Raw) -cne 'existing output') { throw 'Rename overwrote an existing payload.' }
                $Reply.Expansion[$Arch] = @(Get-ChildItem -LiteralPath $Destination -File | Where-Object Name -CNE $Msi.SelectedMsiPath | ForEach-Object {
                    @{ Name = $_.Name; Length = $_.Length; Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
                  })
              }
              try {
                $null = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation Selected-Msi -Options @{ Architecture = 'arm64' }
                throw 'The x64 MSI was incorrectly selected for ARM64.'
              } catch {
                if ($_.Exception.Message -notlike '*but the MSI package architecture is*') { throw }
                $Reply.ArchitectureFailure = $_.Exception.Message
              }
              try {
                $null = Invoke-InstallerFamilyOperation $Fixture -Registry $Registry -Operation Expand -Options @{ DestinationPath = './prompt'; CollisionAction = 'Prompt' }
                throw 'The in-process plugin accepted an interactive expansion.'
              } catch {
                if ($_.Exception.Message -notlike '*noninteractive*CollisionAction Prompt*') { throw }
              }
              if (Test-Path -LiteralPath './prompt') { throw 'Prompt created the destination.' }
            }
            if (Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge) {
              throw 'The in-process backend leaked a parser, umbrella, or worker bridge into the host runspace.'
            }
            if (Test-Path -LiteralPath './ReadOnly') { throw 'A Windows Installer overload created an unintended database copy.' }
            $Reply | ConvertTo-Json -Compress -Depth 45
          } finally { Disable-InstallerParserPreset }
        } -args $HostStage, $Fixture, $Scratch, ([string]$Nested.IsPresent), ([string]$ReadArchiveMsi.IsPresent), $Marker, (Join-Path $Relocated 'Plugins'), $Preset, $ProcessLimit 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
        $Output | ConvertFrom-Json -AsHashtable
      } finally {
        Pop-Location
      }
    }
  }

  It 'stages the licensed parser separately from MSI, PackageModule, and the worker' {
    ((Get-ChildItem -LiteralPath "$Relocated/Plugins" -Directory).Name | Sort-Object) | Should -Be @('Installer.AdvancedInstaller.InProcess', 'Installer.Toolkit')
    foreach ($File in 'LICENSE.GPL2', 'Assets/THIRD-PARTY-NOTICES.md', 'Runtime.ps1') {
      Test-Path -LiteralPath (Join-Path $Plugin $File) -PathType Leaf | Should -BeTrue
    }
    $Hash = (Get-FileHash -LiteralPath "$Relocated/Plugins/Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1").Hash
    $Hash | Should -BeExactly (Get-FileHash -LiteralPath "$Root/Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1").Hash
    $Declarations = Import-PowerShellDataFile -LiteralPath $Manifest
    $Declarations.PrivateData.DumplingsInstallerPlugin.Requires | Should -BeExactly 'advanced-installer-msi'
  }

  It 'uses only the standalone decoder for bounded copying, malformed input, and both AES routes' {
    # Tiny 7z fixtures generated offline from sample.msi containing the five bytes "Codec".
    $archives = @{
      Copy      = 'N3q8ryccAARF1mkoBQAAAAAAAABCAAAAAAAAAFVyCW5Db2RlYwEEBgABCQUABwsBAAEBAAwFAAgKAS3+2zkAAAUBERcAcwBhAG0AcABsAGUALgBtAHMAaQAAABkAFQYBACAAAAAAAA=='
      Encrypted = 'N3q8ryccAASNygLyEAAAAAAAAABiAAAAAAAAAOH5/Stqb4Yvc0LdeKneDgscwC9NAQQGAAEJEAAHCwEAAiQG8QcBElMPYUdV22GsHjeiY7JJqNvE/yEhAQABAAwJBQAICgEt/ts5AAAFARkBABEXAHMAYQBtAHAAbABlAC4AbQBzAGkAAAAZABUGAQAgAAAAAAA='
      Hidden    = 'N3q8ryccAASdiw6DgAAAAAAAAAAuAAAAAAAAAFfPHbJPakSuLgSJ6EMBA4c/1trKT0LnWljiZHs153urOLMhyJbd6rV1aEweNdCbVpCLSYmMLbpUMYBxNNGXOyyileYgftwZ0+Ojgu99FyniF4Uj4G0TDYdolfRnsH+17HOGOmukF7iTTIHMjH/o6iHu0G3Q870XHWKcaRWbSyJqqbSZ7xcGEAEJcAAHCwEAASQG8QcBElMPXFRqz64v0NWUSErjAMxsUQxiCgEvQ5rqAAA='
    }
    $scratch = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'native archive fixtures')).FullName
    foreach ($entry in $archives.GetEnumerator()) {
      [IO.File]::WriteAllBytes((Join-Path $scratch "$($entry.Key).7z"), [Convert]::FromBase64String($entry.Value))
    }
    $bytes = [Convert]::FromBase64String($archives.Copy)
    $bytes[32] = 0  # Damage stored data without touching the catalog CRC.
    [IO.File]::WriteAllBytes((Join-Path $scratch 'Corrupt.7z'), $bytes)
    [IO.File]::WriteAllBytes((Join-Path $scratch 'Truncated.7z'), $bytes[0..($bytes.Length - 2)])
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
      param($Plugin, $Scratch, $Marker, $ProcessLimit)
      $ErrorActionPreference = 'Stop'
      Add-Type -Path $ProcessLimit
      [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
      foreach ($name in 'Runtime', 'Binary', 'FileSystem', 'InstallerDiagnostics') {
        Import-Module "$Plugin/../Installer.Toolkit/Libraries/Infrastructure/$name.psm1" -DisableNameChecking
      }
      $parser = Import-Module "$Plugin/Libraries/Installers/AdvancedInstaller.psm1" -PassThru
      $probe = Get-AdvancedInstallerFormatInfo -Path $Marker -AsProbe
      if ($probe.Applicability -ne 'mismatch' -or ('Dumplings.AdvancedInstaller.SevenZipArchive' -as [type])) { throw 'The outer probe loaded the decoder.' }
      & $parser {
        param($Scratch)
        function Assert-Rejected([scriptblock]$Action, [string]$Message) {
          try { $null = & $Action }
          catch { if ($_.Exception.Message -match $Message) { return }; throw }
          throw "Expected decoder rejection: $Message"
        }
        $copy = Join-Path $Scratch 'Copy.7z'
        $good = Get-AdvancedInstallerArchiveInfo $copy
        $encrypted = Get-AdvancedInstallerArchiveInfo (Join-Path $Scratch 'Encrypted.7z')
        $hidden = Get-AdvancedInstallerArchiveInfo (Join-Path $Scratch 'Hidden.7z')
        if (!$good.HasMsi -or $good.IsEncrypted -or $good.EntryCount -ne 1) { throw 'Bad plain catalog evidence.' }
        if (!$encrypted.IsEncrypted -or $encrypted.HeaderEncrypted -or $encrypted.EncryptedEntryCount -ne 1 -or !$encrypted.HasMsi) { throw 'Bad encrypted data evidence.' }
        if (!$hidden.IsEncrypted -or !$hidden.HeaderEncrypted -or $null -ne $hidden.HasMsi) { throw 'Bad encrypted header evidence.' }
        Rename-Item -LiteralPath (Join-Path $Scratch 'Hidden.7z') -NewName 'Closed.7z'
        Assert-Rejected { Get-AdvancedInstallerArchiveInfo (Join-Path $Scratch 'Truncated.7z') } 'truncated|Invalid.*archive'
        $overBudget = Join-Path $Scratch 'OversizedHeader.7z'
        $header = [IO.File]::ReadAllBytes($copy)[0..31]
        $headerSize = 64MB + 1
        [BitConverter]::GetBytes([uint64]$headerSize).CopyTo($header, 20)
        [BitConverter]::GetBytes([uint32](Get-BinaryCrc32 -Bytes $header -Offset 12 -Count 20)).CopyTo($header, 8)
        $testFile = [IO.File]::Create($overBudget)
        try {
          $testFile.Write($header, 0, $header.Length)
          $testFile.SetLength(32 + [BitConverter]::ToUInt64($header, 12) + $headerSize)
        } finally { $testFile.Dispose() }
        Assert-Rejected { Get-AdvancedInstallerArchiveInfo $overBudget } 'decoder memory budget'
        $destination = Join-Path $Scratch 'out'
        $target = Join-Path $destination 'sample.msi'
        $archive = Open-AdvancedInstallerArchive $copy
        try {
          Assert-Rejected { $archive.WriteEntry(0, $destination, $target, $false, 4) } 'output limit'
          Assert-Rejected { $archive.WriteEntry(0, $destination, "$destination\..\outside.msi", $false, 5) } 'regular path'
        } finally { $archive.Dispose() }
        $null = Expand-AdvancedInstallerArchive $copy $destination -CollisionAction Error
        if ([IO.File]::ReadAllText($target) -cne 'Codec') { throw 'Wrong extracted payload.' }
        Assert-Rejected { Expand-AdvancedInstallerArchive (Join-Path $Scratch 'Corrupt.7z') $destination -CollisionAction Overwrite } 'checksum'
        if ([IO.File]::ReadAllText($target) -cne 'Codec') { throw 'A corrupt archive replaced an existing file.' }
      } $Scratch
      if ('SharpCompress.Archives.ArchiveFactory' -as [type]) { throw 'The standalone reader used SharpCompress.' }
    } -args $Plugin, $scratch, $Marker, $ProcessLimit 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
  }

  It 'selects both pinned Cjwdev MSI payloads through the preset, without a worker' {
    $Zip = Resolve-DumplingsTestFixturePath $Cjwdev.input.cachePath
    if (-not (Test-Path -LiteralPath $Zip -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Zip"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Zip) | Should -BeExactly $Cjwdev.input.sha256
    $Fixture = Join-Path $TestDrive $Cjwdev.input.zipMember.name
    $Archive = [IO.Compression.ZipFile]::OpenRead($Zip)
    try {
      [IO.Compression.ZipFileExtensions]::ExtractToFile($Archive.GetEntry($Cjwdev.input.zipMember.name), $Fixture)
    } finally {
      $Archive.Dispose()
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Cjwdev.input.zipMember.sha256
    $Proof = Invoke-AdvancedInstallerProof $Fixture Cjwdev -Nested
    $Proof.Auto.Candidates | Should -BeExactly 'advanced-installer'
    $Proof.Marker.Applicability | Should -BeExactly 'mismatch'
    $Proof.Inspect.Result.ConfigurationEntry | Should -BeExactly 'AccountResetInstaller.ini'
    $Outer = $Cjwdev.checks | Where-Object operation -EQ 'advanced-installer.inspect'
    foreach ($Field in $Outer.expected.GetEnumerator()) { $Proof.Inspect.Result[$Field.Key] | Should -BeExactly $Field.Value }
    foreach ($Field in $Outer.selection.GetEnumerator()) { $Proof.Inspect.Result.MsiPayloadSelection[$Field.Key] | Should -BeExactly $Field.Value }
    $Proof.FormatInfo.FormatProfileId | Should -BeExactly $Proof.Detect.Result.FormatProfileId
    foreach ($Check in $Cjwdev.checks | Where-Object operation -EQ 'advanced-installer.selected-msi') {
      if ($Check.error) {
        $Proof.ArchitectureFailure | Should -BeExactly $Check.error
        continue
      }
      foreach ($Field in $Check.expected.GetEnumerator()) {
        $Proof.Selected[$Check.architecture][$Field.Key] | Should -BeExactly $Field.Value
      }
      foreach ($Field in $Cjwdev.selectedMsiIdentity.GetEnumerator()) {
        $Proof.Selected[$Check.architecture][$Field.Key] | Should -BeExactly $Field.Value
      }
      $Payloads = $Proof.Expansion[$Check.architecture]
      $Payloads | Should -HaveCount 1
      $Payloads[0].Length | Should -Be $Check.payload.length
      $Payloads[0].Sha256 | Should -BeExactly $Check.payload.sha256
    }
  }

  It 'reads the TeraCopy 3.9 MSI from its nested 7z through the preset' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'teracopy3.9.exe')
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly '9DFA57C6DD935F72E7E8254146CD143528FE962D2C2F518C2D6511D4D1150A3A'
    $Proof = Invoke-AdvancedInstallerProof $Fixture TeraCopy -ReadArchiveMsi
    $Proof.Detect.Applicability | Should -BeExactly 'match'
    $Proof.Inspect.Result.Family | Should -BeExactly 'Advanced Installer'
    $Proof.Inspect.Result.MsiPayloadSelection.SourceKind | Should -BeExactly 'EmbeddedArchive'
    $Proof.ArchiveMsi.SelectedMsiPath | Should -BeExactly '5DE3EEA\TeraCopy.x64.msi'
    $Proof.ArchiveMsi.PackageArchitecture | Should -BeExactly 'x64'
    $Proof.ArchiveMsi.ProductCode | Should -BeExactly '{F8B0BB18-B1E6-4821-8C5B-883AA5DE3EEA}'
  }
}
