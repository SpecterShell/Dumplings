#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Installer composition isolation' -Tag Offline {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    Import-Module powershell-yaml -ErrorAction Stop
    Import-Module "$Repo/Core/Libraries/PluginPreset.psm1" -ErrorAction Stop
    Import-Module "$Repo/Core/Libraries/PluginRuntime.psm1" -ErrorAction Stop
    Import-Module "$Repo/Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1" -ErrorAction Stop

    $Manifests = @{}
    foreach ($Label in 'first', 'second') {
      $Owner = (New-Item -ItemType Directory -Path "$TestDrive/$Label").FullName
      $Manifests[$Label] = Join-Path $Owner 'FixtureFamily.psd1'
      Set-Content -LiteralPath $Manifests[$Label] -Value @'
@{
  RootModule = 'FixtureFamily.psm1'
  ModuleVersion = '1.0.0'
  FunctionsToExport = @('New-DumplingsCompositionFixtureFamily')
  PrivateData = @{ DumplingsInstallerPlugin = @{
    ContractVersion = 1; Id = 'composition-fixture'; Factory = 'New-DumplingsCompositionFixtureFamily'
    Requires = @('fixture.clock')
  } }
}
'@
      Set-Content -LiteralPath "$Owner/FixtureFamily.psm1" -Value @'
function New-DumplingsCompositionFixtureFamily {
  [CmdletBinding()]
  param($Configuration, $Services)
  $Origin = Split-Path -Leaf $PSScriptRoot
  $Clock = $Services['fixture.clock']
  $Inspect = {
    if (!$Clock.CanRead) { throw 'The provider was disposed.' }
    "$Origin/$($Clock.ToArray()[0])"
  }.GetNewClosure()
  @{
    Id = 'composition-fixture'; Aliases = @('composed-fixture')
    Probe = { @{ Applicability = 'match'; Role = 'outer' } }
    Operations = @{ Inspect = $Configuration.BadContract ? 'not a callback' : $Inspect }
  }
}
'@
    }
    $Fixture = Join-Path $TestDrive 'fixture.txt'
    Set-Content -LiteralPath $Fixture -Value 'Static composition fixture.'

    function New-CompositionClock([string]$Id, [byte]$Value, [Collections.Generic.List[IO.MemoryStream]]$Opened) {
      @{
        Id = $Id; Provides = @('fixture.clock')
        Apply = {
          param($Context)
          $Clock = [IO.MemoryStream]::new([byte[]]@($Value))
          $Opened.Add($Clock)
          $Context.Scope.Own($Clock)
          $Context.Provide('fixture.clock', $Clock)
        }.GetNewClosure()
      }
    }
  }

  It 'uses identical factory and family names independently in two live compositions' {
    function New-DumplingsCompositionFixtureFamily { 'ambient' }
    $Opened = [Collections.Generic.List[IO.MemoryStream]]::new()
    $Runtimes = [Collections.Generic.List[IDisposable]]::new()
    try {
      foreach ($Label in 'first', 'second') {
        $Value = $Label -ceq 'first' ? 11 : 22
        $Clock = New-CompositionClock 'fixture-clock' $Value $Opened
        $Parser = New-InstallerFamilyPluginDefinition -Path $Manifests[$Label]
        $Runtimes.Add((Start-DumplingsPluginRuntime -Plugin $Parser, $Clock -Confirm:$false))
      }
      $First = New-InstallerFamilyRegistry -Plugin ($Runtimes[0].Registry.Resolve('installer.family', 'composition-fixture'))
      $Second = New-InstallerFamilyRegistry -Plugin ($Runtimes[1].Registry.Resolve('installer.family', 'composition-fixture'))
      (Invoke-InstallerFamilyOperation -Path $Fixture -Family composed-fixture -Registry $First).Result | Should -BeExactly 'first/11'
      (Invoke-InstallerFamilyOperation -Path $Fixture -Family composed-fixture -Registry $Second).Result | Should -BeExactly 'second/22'
      New-DumplingsCompositionFixtureFamily | Should -BeExactly 'ambient'

      $Runtimes[0].Dispose()
      $Opened[0].CanRead | Should -BeFalse
      $Opened[1].CanRead | Should -BeTrue
      (Invoke-InstallerFamilyOperation -Path $Fixture -Family composed-fixture -Registry $Second).Result | Should -BeExactly 'second/22'
    } finally {
      foreach ($Runtime in $Runtimes) { $Runtime.Dispose() }
    }
    $Opened.Count | Should -Be 2
    @($Opened | Where-Object CanRead) | Should -BeNullOrEmpty
  }

  It 'keeps the old provider live through failed reloads and releases it on an empty preset' {
    $Opened = [Collections.Generic.List[IO.MemoryStream]]::new()
    $Catalog = @(
      New-InstallerFamilyPluginDefinition -Path $Manifests['first']
      New-CompositionClock 'fixture-clock' 11 $Opened
      New-CompositionClock 'other-clock' 22 $Opened
    )
    $Path = Join-Path $TestDrive 'isolation.yaml'
    $Clock = '  clock: { Plugin: fixture-clock }'
    $Parser = '  parser: { Plugin: composition-fixture }'
    try {
      Set-Content -LiteralPath $Path -Value @('Version: 1', 'Instances:', $Clock, $Parser)
      Enable-InstallerParserPreset -Path $Path -Catalog $Catalog
      $Original = Get-EnabledInstallerFamilyRegistry
      $Opened.Count | Should -Be 1

      $InvalidCases = @(
        @{ Rows = @($Parser); Opened = 0; Message = '*no instance provides*' }
        @{ Rows = @($Clock, '  other: { Plugin: other-clock }', $Parser); Opened = 0; Message = '*ambiguous requirement*' }
        @{ Rows = @($Clock, '  parser: { Plugin: composition-fixture, Config: { BadContract: true } }'); Opened = 1; Message = '*Invalid operation*' }
        @{ Rows = @($Clock, $Parser, '  duplicate: { Plugin: composition-fixture }'); Opened = 1; Message = '*duplicate installer family name*' }
      )
      foreach ($Invalid in $InvalidCases) {
        $PriorCount = $Opened.Count
        Set-Content -LiteralPath $Path -Value (@('Version: 1', 'Instances:') + $Invalid.Rows)
        { Enable-InstallerParserPreset -Path $Path -Catalog $Catalog } | Should -Throw $Invalid.Message
        $Opened.Count | Should -Be ($PriorCount + $Invalid.Opened)
        [object]::ReferenceEquals($Original, (Get-EnabledInstallerFamilyRegistry)) | Should -BeTrue
        (Invoke-InstallerFamilyOperation -Path $Fixture -Family composed-fixture).Result | Should -BeExactly 'first/11'
        @($Opened | Where-Object CanRead) | Should -HaveCount 1
        $Opened[0].CanRead | Should -BeTrue
      }

      Set-Content -LiteralPath $Path -Value @('Version: 1', 'Instances: {}')
      Enable-InstallerParserPreset -Path $Path -Catalog $Catalog
      (Get-EnabledInstallerFamilyRegistry).Plugins | Should -BeNullOrEmpty
      @($Opened | Where-Object CanRead) | Should -BeNullOrEmpty
      Get-Command New-DumplingsCompositionFixtureFamily -ListImported -ErrorAction Ignore | Should -BeNullOrEmpty
    } finally { Disable-InstallerParserPreset }
  }
}
