#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Independent Installer.MSI.InProcess' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").Path
    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Legacy = (& $Build -Destination (Join-Path $TestDrive 'host stage') -Plugin Installer.MSI -IncludeCore).FullName
    $Independent = (& $Build -Destination (Join-Path $TestDrive 'independent stage') -Plugin Installer.MSI.InProcess).FullName
    $Package = Join-Path $Independent 'Plugins/Installer.MSI.InProcess'
    $Manifest = Join-Path $Package 'Installer.MSI.InProcess.psd1'
    $Nsis = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'BongoCat_1.1.0_x64-setup.exe')
    $Limit = Join-Path $PSScriptRoot 'Support/ChildProcessLimit.cs'
    $Work = (New-Item -Path (Join-Path $TestDrive 'caller location') -ItemType Directory).FullName
    $Cfb = Join-Path $Work 'signature-only.msi'
    [IO.File]::WriteAllBytes($Cfb, [Convert]::FromHexString('D0CF11E0A1B11AE1'))
    $Preset = Join-Path $TestDrive 'managed-msi.yaml'
    Set-Content -LiteralPath $Preset -Value @'
Version: 1
Instances:
  msi:
    Plugin: msi
    Config: { Reader: Managed }
'@

    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/MsiTableDataFixture.ps1')
    $NonProduct = Join-Path $Work 'managed-non-product.msi'
    $Schema = @(@('Property', 1, 'Property', 0x2D48), @('Property', 2, 'Value', 0x1F00))
    $Catalog = New-TestMsiTableDataCatalog -Names @('Property') -ColumnRows $Schema -Strings @('Property', 'Value', 'ProductName', 'Not a product')
    $Member = New-TestMsiTableDataCompoundMember -Entries @(
      @{ Name = 'Root Entry'; Start = 5; Size = 1024 }
      @{ Name = '_StringPool'; Start = 0; Data = $Catalog.Pool }
      @{ Name = '_StringData'; Start = 1; Data = $Catalog.StringData }
      @{ Name = '_Tables'; Start = 2; Data = $Catalog.Tables }
      @{ Name = '_Columns'; Start = 3; Data = $Catalog.Columns }
      @{ Name = 'Property'; Start = 4; Data = [byte[]]@(3, 0, 4, 0) }
    )
    [IO.File]::WriteAllBytes($NonProduct, $Member.Bytes)

    function Invoke-MsiStageProof ([string]$Fixture, [string]$Alias, [switch]$UseLegacy, [switch]$ExplicitNative) {
      $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
        param($HostStage, $Manifest, $Work, $Fixture, $Alias, $Nsis, $Cfb, $Limit, $ExplicitNative)
        $ErrorActionPreference = 'Stop'
        Set-Location -LiteralPath $Work
        if ($Manifest) {
          Add-Type -LiteralPath $Limit
          [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
          $null = & (Join-Path $HostStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
          $Runspaces = @(Get-Runspace).InstanceId
          $FileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
          $Family = if ($ExplicitNative -ceq 'True') { Import-InstallerFamilyPlugin -Path $Manifest -Configuration @{ Reader = 'Native' } }
          else { Import-InstallerFamilyPlugin -Path $Manifest }
          if (([Management.Automation.PSTypeName]'Microsoft.Deployment.WindowsInstaller.Database').Type) {
            throw 'Loading the plugin descriptor eagerly loaded DTF.'
          }
        } else {
          $null = & (Join-Path $HostStage 'Import-Plugins.ps1') -Plugin Installer.MSI
          $Family = & "$HostStage/Plugins/Installer.MSI/Libraries/Installers/MsiHostFamily.ps1"
          if (Get-Command Get-AdvancedInstallerMsiService -ListImported -ErrorAction Ignore) { throw 'The MSI host imports the Advanced Installer service.' }
        }
        $Registry = New-InstallerFamilyRegistry -Plugin $Family
        $Detected = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect
        $Inspected = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Family $Alias -Operation Inspect
        if ($Inspected.DiagnosticKind) { throw "MSI inspection failed: $($Inspected.DiagnosticMessage)" }
        $Expand = if (!$Manifest) { Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Expand }

        # A valid product database container still needs a ProductCode.
        $NonProduct = Join-Path $Work "property-only-$PID.msi"
        $Database = [Microsoft.Deployment.WindowsInstaller.Database]::new($NonProduct, [Microsoft.Deployment.WindowsInstaller.DatabaseOpenMode]::Create)
        try {
          $Database.Execute('CREATE TABLE `Property` (`Property` CHAR(72) NOT NULL, `Value` CHAR(0) NOT NULL PRIMARY KEY `Property`)')
          $Database.Execute('INSERT INTO `Property` (`Property`, `Value`) VALUES (''ProductName'', ''No ProductCode'')')
          $Database.Commit()
        } finally {
          $Database.Close()
        }
        $Mismatches = @(foreach ($Path in $Nsis, $Cfb, $NonProduct) {
            Invoke-InstallerFamilyOperation -Path $Path -Registry $Registry -Operation Detect | Select-Object Applicability, Candidates
          })
        if ($Manifest) {
          if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $FileSystem -or
            (Get-Command Get-MsiInstallerInfo, Get-MsiPluginProbe, Get-AdvancedInstallerMsiService, Invoke-InstallerBridgeCommand -ErrorAction Ignore) -or
            (Get-Module -All -Name MSI, MSIPlugin, PackageModule, InstallerParsers, InstallerBridge)) {
            throw 'The independent plugin changed the host command table.'
          }
          if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The plugin leaked a runspace.' }
        }
        [ordered]@{
          ProcessId      = $PID
          Family         = $Family.Id
          Aliases        = $Family.Aliases
          Operations     = @($Family.Operations.Keys)
          Detected       = $Detected
          Inspected      = $Inspected
          Expansion      = $Expand.DiagnosticKind
          Mismatches     = $Mismatches
          DtfPath        = [Microsoft.Deployment.WindowsInstaller.Database].Assembly.Location
          DtfPackagePath = [Microsoft.Deployment.WindowsInstaller.Package.InstallPackage].Assembly.Location
        } | ConvertTo-Json -Depth 80 -Compress -WarningAction Stop
      } -args $Legacy, ($UseLegacy ? '' : $Manifest), $Work, $Fixture, $Alias, $Nsis, $Cfb, $Limit, $ExplicitNative.IsPresent 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      return , ([Text.Json.Nodes.JsonNode]::Parse(($Output -join "`n")))
    }

    function Invoke-MsiManagedStageProof ([string]$Fixture) {
      $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
        param($HostStage, $Manifest, $Preset, $Work, $Fixture, $Cfb, $NonProduct, $Limit)
        $ErrorActionPreference = 'Stop'
        Set-Location -LiteralPath $Work
        Add-Type -LiteralPath $Limit
        [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
        $null = & (Join-Path $HostStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit -Runtime
        if ((Get-EnabledInstallerFamilyRegistry).Plugins.Count) { throw 'The host selected MSI without a preset.' }
        $Catalog = New-InstallerFamilyPluginDefinition -Path $Manifest
        $Runspaces = @(Get-Runspace).InstanceId
        Enable-InstallerParserPreset -Path $Preset -Catalog $Catalog
        try {
          $Registry = Get-EnabledInstallerFamilyRegistry
          # Constructing a second descriptor must neither load its reader nor change the active one.
          $null = Import-InstallerFamilyPlugin -Path $Manifest -Configuration @{ Reader = 'Native' }
          $Detect = Invoke-InstallerFamilyOperation -Path $Fixture -Operation Detect
          $Inspect = Invoke-InstallerFamilyOperation -Path $Fixture -Family 'Windows Installer' -Operation Inspect
          if ($Inspect.DiagnosticKind) { throw "Managed MSI inspection failed: $($Inspect.DiagnosticMessage)" }
          $Unsupported = Invoke-InstallerFamilyOperation -Path $Fixture -Family msi -Operation Inspect -Options @{ TransformPath = 'does-not-exist.mst' }
          $Mismatches = @(foreach ($Path in $Cfb, $NonProduct) { Invoke-InstallerFamilyOperation -Path $Path -Operation Detect | Select-Object Applicability, Candidates })
          $Dtf = @([AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -like 'Microsoft.Deployment.WindowsInstaller*' })
          if ($Dtf.Count) { throw "The managed reader loaded DTF: $($Dtf.FullName -join ', ')" }
          if (Get-Command Get-MsiManagedInstallerInfo, Get-MsiManagedPluginProbe, Get-MsiInstallerInfo, Get-AdvancedInstallerMsiService -ErrorAction Ignore) {
            throw 'The managed plugin changed the host command table.'
          }
          if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The managed plugin leaked a runspace.' }
          @{
            Family      = @($Registry.Plugins.Id)
            Detect      = $Detect
            Inspect     = $Inspect
            Unsupported = $Unsupported
            Mismatches  = $Mismatches
          } | ConvertTo-Json -Depth 80 -Compress -WarningAction Stop
        } finally { Disable-InstallerParserPreset }
      } -args $Legacy, $Manifest, $Preset, $Work, $Fixture, $Cfb, $NonProduct, $Limit 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      return , ([Text.Json.Nodes.JsonNode]::Parse(($Output -join "`n")))
    }
  }

  It 'stages the private parser and the existing probe without the host service or worker' {
    Import-Module "$Independent/PluginLayout.psm1"
    $Layout = Read-DumplingsPluginStore -Path $Independent
    $Layout.Order | Should -Contain 'Installer.MSI'
    $Layout.Order | Should -Not -Contain 'Installer.AdvancedInstaller'
    $Layout.Order | Should -Not -Contain 'Installer.ParserWorker'
    $Layout.Plugins['Installer.MSI'].Runtime | Should -BeNullOrEmpty
    $Layout.Plugins['Installer.MSI.InProcess'].Requires | Should -Be @('Installer.MSI', 'Installer.Toolkit')
    $Layout.Plugins['Installer.MSI.InProcess'].Runtime | Should -BeExactly 'Runtime.ps1'
    $FileMap = Join-Path $PSScriptRoot 'Support/Get-StoreOwnerFileMap.ps1'
    (& $FileMap $Package -IncludeDevelopment) |
      Should -BeExactly (& $FileMap "$Repo/Modules/Dumplings.Plugins/Plugins/Installer.MSI.InProcess")
    $Names = (Get-ChildItem -LiteralPath $Package -File -Recurse).Name
    $Names | Should -Not -Contain 'Installer.AdvancedInstaller.MsiService.psm1'
    $Names | Should -Not -Contain 'Cli.ps1'
  }

  It 'rejects invalid reader selection and unknown configuration' {
    $Adapter = Import-Module -Name $Manifest -Scope Local -PassThru -ErrorAction Stop
    $Factory = $Adapter.ExportedFunctions['New-MsiInProcessFamilyPlugin']
    { & $Factory -Configuration @{ Reader = 'Auto' } } | Should -Throw '*Reader must be Native or Managed*'
    { & $Factory -Configuration @{ Reader = $null } } | Should -Throw '*Reader must be Native or Managed*'
    { & $Factory -Configuration @{ Unexpected = 'Native' } } | Should -Throw '*Unknown in-process MSI configuration key*'
  }

  It 'matches legacy detection and full inspection for <Asset>, while rejecting NSIS and non-product CFB' -ForEach @(
    @{
      Asset = 'ScreenToGif-2.43.2-x64.msi'; Alias = 'wix'; Builder = 'WiX'
      Sha256 = '37AA0A58DAEAFBB068ED5039D93892399A25568610B63B7D1E6C3F007D10B8CC'
    }
    @{
      Asset = 'Tower-13.1.576.msi'; Alias = 'Windows Installer'; Code = '{4CA4189D-43E0-43C0-B1C5-6252F565CE71}'
      Sha256 = '6CEB4DCB29C54F0063A6B07A39820DD5D06327E3C2517BE10F1D45F9D4B093C4'
    }
  ) {
    $Source = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $Asset)
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf) -or -not (Test-Path -LiteralPath $Nsis -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing cached MSI or NSIS fixture: $Source or $Nsis"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Source) | Should -BeExactly $Sha256
    $Fixture = "$Asset [renamed].bin"
    Copy-Item -LiteralPath $Source -Destination (Join-Path $Work $Fixture)
    $Expected = Invoke-MsiStageProof -Fixture $Fixture -Alias $Alias -UseLegacy
    $Actual = Invoke-MsiStageProof -Fixture $Fixture -Alias $Alias
    $Actual['ProcessId'].ToString() | Should -Not -Be $Expected['ProcessId'].ToString()
    $Actual['Family'].ToString() | Should -BeExactly 'msi'
    $Actual['Aliases'].ToString() | ConvertFrom-Json | Should -Be @('wix', 'Windows Installer')
    @($Actual['Operations'].ToString() | ConvertFrom-Json | Sort-Object) | Should -Be @('Expand', 'Inspect')
    $Actual['Detected']['Applicability'].ToString() | Should -BeExactly 'match'
    $Actual['Detected']['Result']['ProductCode'].ToString() | Should -Match '^\{[0-9a-f-]{36}\}$'
    $Actual['Inspected']['Result']['Path'].ToString() | Should -BeExactly (Join-Path $Work $Fixture)
    if ($Builder) { $Actual['Inspected']['Result']['InstallerBuilder'].ToString() | Should -BeExactly $Builder }
    if ($Code) { $Actual['Inspected']['Result']['ProductCode'].ToString() | Should -BeExactly $Code }
    $Expected['Expansion'].ToString() | Should -BeExactly 'Unsupported'
    foreach ($Mismatch in $Actual['Mismatches']) {
      $Mismatch['Applicability'].ToString() | Should -BeExactly 'mismatch'
      $Mismatch['Candidates'].Count | Should -Be 0
    }
    $MsiAssemblies = Join-Path $Independent 'Plugins/Installer.MSI/Assets/Assemblies'
    $Actual['DtfPath'].ToString() | Should -BeExactly (Join-Path $MsiAssemblies 'Microsoft.Deployment.WindowsInstaller.dll')
    $Actual['DtfPackagePath'].ToString() | Should -BeExactly (Join-Path $MsiAssemblies 'Microsoft.Deployment.WindowsInstaller.Package.dll')
    foreach ($Field in 'Aliases', 'Detected', 'Inspected', 'Mismatches') {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Actual[$Field], $Expected[$Field]) | Should -BeTrue -Because "$Field must match the legacy MSI provider"
    }
  }

  It 'selects Managed through the preset without DTF and inspects <Asset>' -ForEach @(
    @{ Asset = 'ScreenToGif-2.43.2-x64.msi'; Builder = 'WiX'; CompareNative = $true }
    @{ Asset = 'ProjectViewer_365_PC_26.4.1290.msi'; Builder = 'InstallShield'; EmbeddedScript = $true }
  ) {
    $Source = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $Asset)
    if (!(Test-Path -LiteralPath $Source -PathType Leaf)) { Set-ItResult -Skipped -Because "Missing cached MSI fixture: $Source"; return }
    $Pin = Get-Content -LiteralPath "$Source.fixture.json" -Raw -ErrorAction Stop | ConvertFrom-Json
    (Get-DumplingsTestFixtureHash -Path $Source) | Should -BeExactly $Pin.Sha256
    $Fixture = "$Asset [managed].bin"
    Copy-Item -LiteralPath $Source -Destination (Join-Path $Work $Fixture)
    $Actual = Invoke-MsiManagedStageProof -Fixture $Fixture
    $Actual['Family'].ToString() | ConvertFrom-Json | Should -BeExactly 'msi'
    $Actual['Detect']['Applicability'].ToString() | Should -BeExactly 'match'
    $Actual['Detect']['Result']['ProductCode'].ToString() | Should -Match '^{[0-9a-f-]{36}}$'
    $Actual['Inspect']['Result']['InstallerBuilder'].ToString() | Should -BeExactly $Builder
    $Actual['Unsupported']['DiagnosticKind'].ToString() | Should -BeExactly 'Incomplete'
    $Actual['Unsupported']['DiagnosticMessage'].ToString() | Should -Match "does not support option 'TransformPath'"
    foreach ($Mismatch in $Actual['Mismatches']) {
      $Mismatch['Applicability'].ToString() | Should -BeExactly 'mismatch'
      $Mismatch['Candidates'].Count | Should -Be 0
    }
    if ($CompareNative) {
      $Native = Invoke-MsiStageProof -Fixture $Fixture -Alias 'Windows Installer' -ExplicitNative
      foreach ($Field in 'Result', 'Applicability', 'Family') {
        [Text.Json.Nodes.JsonNode]::DeepEquals($Actual['Inspect'][$Field], $Native['Inspected'][$Field]) |
          Should -BeTrue -Because "$Field must match explicit Native"
      }
    }
    if ($EmbeddedScript) {
      $Info = $Actual['Inspect']['Result']['InstallShieldScriptInfo']
      $Info['BinaryName'].ToString() | Should -BeExactly 'ISSetup.dll'
      $Info['EntryPoints'].Count | Should -BeGreaterThan 0
      $Info['Analysis'] | Should -Not -BeNullOrEmpty
      $Info['ExtractedFiles'].ToString() | Should -Match 'Setup\.inx'
      $Info['Diagnostics'].ToJsonString() | Should -Not -Match 'Embedded InstallScript custom-action analysis failed'
    }
  }
}
