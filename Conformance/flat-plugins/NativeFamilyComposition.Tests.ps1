#Requires -Version 7.4
# SPDX-License-Identifier: MIT
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester makes BeforeAll variables visible to It blocks.')]
param ()

Describe 'Independent PackageModule family composition' -Skip:(-not $IsWindows) {
  BeforeAll {
    $root = (Get-Item "$PSScriptRoot/../..").FullName
    . "$root/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
    $packages = @((Get-ChildItem "$root/Modules/Dumplings.Plugins/Plugins" -Filter 'Installer.*.psd1' -File -Recurse).BaseName +
      'Installer.NSIS.InProcess' | Sort-Object -CaseSensitive -Unique)
    $stage = (& "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination (Join-Path $TestDrive 'installation') `
        -Plugin ($packages + @('Installer.Toolkit', 'Installer.AdvancedInstaller')) -IncludeCore).FullName
    $bongo = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'BongoCat_1.1.0_x64-setup.exe')
  }

  It 'rejects an arbitrary ZIP and selects only NSIS for an unrelated real installer' {
    if (!(Test-Path -LiteralPath $bongo -PathType Leaf)) { Set-ItResult -Skipped -Because "Missing offline fixture: $bongo"; return }
    $decoy = Join-Path $TestDrive 'ordinary.exe'
    $zip = [IO.Compression.ZipFile]::Open($decoy, 'Create')
    try { $null = $zip.CreateEntry('readme.txt') } finally { $zip.Dispose() }
    $text = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param ($stage, $decoy, $bongo)
      $ErrorActionPreference = 'Stop'
      Import-Module "$stage/PluginLayout.psm1" -Scope Local -ErrorAction Stop
      $null = & "$stage/Import-Plugins.ps1" -Plugin Installer.AdvancedInstaller -Runtime
      $manifests = Get-ChildItem "$stage/Plugins/*/Installer.*.psd1" -File
      $definitions = @(foreach ($manifest in $manifests) { New-InstallerFamilyPluginDefinition -Path $manifest.FullName })
      $capability = & "$stage/Plugins/Installer.AdvancedInstaller/Runtime.ps1"
      $capability.Id = 'Installer.AdvancedInstaller'
      $runtime = Start-DumplingsPluginRuntime -Plugin (@($capability) + $definitions) -Confirm:$false
      try {
        $families = @(foreach ($definition in $definitions) { $runtime.Registry.Resolve('installer.family', $definition.Id) })
        $registry = New-InstallerFamilyRegistry -Plugin $families
        $negative = Invoke-InstallerFamilyOperation -Path $decoy -Operation Detect -Registry $registry
        $positive = Invoke-InstallerFamilyOperation -Path $bongo -Operation Detect -Registry $registry
        [pscustomobject]@{ Packages = @($manifests.BaseName); Count = $families.Count; Probed = $positive.Evidence.Count; First = $negative.Applicability; Second = $positive.Candidates } | ConvertTo-Json -Compress
      } finally { $runtime.Dispose() }
    } -args $stage, $decoy, $bongo
    $LASTEXITCODE | Should -Be 0
    $result = $text | ConvertFrom-Json
    $result.Packages | Sort-Object -CaseSensitive | Should -Be $packages
    $result.Count | Should -Be $packages.Count
    $result.Probed | Should -Be $result.Count
    $result.First | Should -BeExactly 'mismatch'
    $result.Second | Should -Be @('nsis')
  }
}
