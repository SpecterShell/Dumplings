#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Opt-in external in-process Inno plugin' -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $hostStage = (& $build -Destination (Join-Path $TestDrive 'standalone host') -Plugin Installer.Toolkit).FullName
    $stage = (& $build -Destination (Join-Path $TestDrive 'external inno') -Plugin Installer.Inno.InProcess).FullName
    $pluginRoot = Join-Path $stage 'Plugins/Installer.Inno.InProcess'
    $manifest = Join-Path $pluginRoot 'Installer.Inno.InProcess.psd1'
    $proof = Join-Path $PSScriptRoot 'Support/Invoke-InnoPluginProof.ps1'
    $pwsh = Join-Path $PSHOME 'pwsh.exe'

    function Invoke-InnoOracle ([string]$Action, [string]$Fixture, [hashtable]$Options = @{}) {
      $argument = ConvertTo-Json -InputObject (@{ Path = $Fixture } + $Options) -Compress
      $output = & $pwsh -NoProfile -NonInteractive -Command {
        param($Manifest, $Action, $Argument)
        $ErrorActionPreference = 'Stop'
        $module = Import-Module -Name $Manifest -PassThru
        $native = & $module.ExportedCommands['New-InnoFamilyPlugin']
        $result = & $native.InvokeAction $Action (ConvertFrom-Json -InputObject $Argument -AsHashtable)
        ConvertTo-Json -InputObject $result -Depth 100 -Compress -WarningAction Stop
      } -args $manifest, $Action, $argument 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
      $output -join "`n"
    }

    function Invoke-InnoPluginProof ([string]$Fixture, [string]$WorkDirectory, [switch]$MultiDisk) {
      $output = & $pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $proof -HostStage $hostStage -PluginManifest $manifest -Fixture $Fixture -WorkDirectory $WorkDirectory -MultiDisk:$MultiDisk 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
      $output -join "`n"
    }

    function Assert-InnoPayloadParity ($Payloads, [string]$OutputRoot, [string]$OracleJson) {
      $paths = @($OracleJson | ConvertFrom-Json)
      $Payloads | Should -HaveCount $paths.Count
      for ($index = 0; $index -lt $paths.Count; $index++) {
        $file = Get-Item -LiteralPath $paths[$index]
        $Payloads[$index].Path | Should -BeExactly ([IO.Path]::GetRelativePath($OutputRoot, $file.FullName))
        $Payloads[$index].Length | Should -Be $file.Length
        $Payloads[$index].Sha256 | Should -BeExactly (Get-FileHash -LiteralPath $file.FullName).Hash
      }
    }
  }

  It 'stages an independent module without adding it to the host or copying the worker' {
    (Get-ChildItem -LiteralPath (Join-Path $hostStage 'Plugins') -Directory).Name | Should -BeExactly 'Installer.Toolkit'
    ((Get-ChildItem -LiteralPath (Join-Path $stage 'Plugins') -Directory).Name | Sort-Object) | Should -Be @('Installer.Inno.InProcess', 'Installer.Toolkit')
    Get-ChildItem -LiteralPath $stage -Filter 'Cli.ps1' -Recurse | Should -BeNullOrEmpty
    (Test-ModuleManifest -Path $manifest).ExportedFunctions.Keys | Should -BeExactly 'New-InnoFamilyPlugin'

    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$repo/Modules/Dumplings.Plugins" -Stage $stage -Plugin Installer.Inno.InProcess
    foreach ($path in 'Assets/THIRD-PARTY-NOTICES.md', 'Assets/Licenses/IFPSTools.NET.txt', 'Assets/Licenses/IFPSLibDependencies.txt', 'Libraries/Installers/Inno.psm1') {
      Test-Path -LiteralPath (Join-Path $pluginRoot $path) -PathType Leaf | Should -BeTrue -Because $path
    }
  }

  It 'shares adapter type data across inspections without sharing parser state' {
    $root = Join-Path $TestDrive 'isolated probe/Installer.Inno.InProcess'
    $native = New-Item -ItemType Directory -Path (Join-Path $root 'Libraries/Installers') -Force
    foreach ($file in 'Installer.Inno.InProcess.psd1', 'Installer.Inno.InProcess.psm1') {
      Copy-Item -LiteralPath (Join-Path $pluginRoot $file) -Destination $root
    }
    Copy-Item -LiteralPath "$stage/Plugins/Installer.Toolkit" -Destination (Split-Path -Parent $root) -Recurse
    Set-Content -LiteralPath (Join-Path $native.FullName 'Inno.psm1') -Value @'
$script:calls = 0
function Get-InnoInfo {
  [CmdletBinding()]
  param([string]$Path)
  $script:calls++
  $probe = [pscustomobject]@{ PSTypeName = 'Dumplings.Test.InnoRetention' }
  [pscustomobject]@{ Marker = $probe.Marker; Calls = $script:calls; Runspace = [runspace]::DefaultRunspace.InstanceId }
}
'@
    $module = Import-Module -Name (Join-Path $root 'Installer.Inno.InProcess.psd1') -PassThru -Scope Local
    try {
      $first = & $module.ExportedCommands['New-InnoFamilyPlugin']
      # A recognizable extended member distinguishes the adapter's table from
      # both default per-call tables and any type data in the caller.
      & $module {
        $data = [Management.Automation.Runspaces.TypeData]::new('Dumplings.Test.InnoRetention')
        $data.Members.Add('Marker', [Management.Automation.Runspaces.NotePropertyData]::new('Marker', 'adapter'))
        $Script:InnoTypeTable.AddType($data)
      }
      $second = & $module.ExportedCommands['New-InnoFamilyPlugin']
      $a = & $first.Operations.Inspect $manifest @{} $null
      $b = & $second.Operations.Inspect $manifest @{} $null
      $a.Marker | Should -BeExactly 'adapter'
      $b.Marker | Should -BeExactly 'adapter'
      $a.Calls | Should -Be 1
      $b.Calls | Should -Be 1
      $a.Runspace | Should -Not -Be $b.Runspace
      Get-TypeData -TypeName Dumplings.Test.InnoRetention | Should -BeNullOrEmpty
    } finally { Remove-Module -ModuleInfo $module }
  }

  It 'matches WinSCP format, metadata, script evidence, and embedded extraction against the direct action' {
    $fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'winscp-6.5.6-setup.exe')
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly '4488C493BAFCA6AF4E7AE54ED39CB71479E65DC192C4D1A471647BF9CB9D6DB0'

    $external = Join-Path $TestDrive 'WinSCP in-process'
    $oracle = Join-Path $TestDrive 'WinSCP direct action'
    foreach ($directory in $external, $oracle) {
      $payloadDirectory = New-Item -Path (Join-Path $directory 'payloads') -ItemType Directory
      Set-Content -LiteralPath (Join-Path $payloadDirectory.FullName 'WinSCP.exe') -Value 'existing output' -NoNewline
    }

    $json = Invoke-InnoPluginProof -Fixture $fixture -WorkDirectory $external
    $parsed = $json | ConvertFrom-Json -AsHashtable
    $parsed.ChildCreationError | Should -Be 1816
    $parsed.Detect.Applicability | Should -BeExactly 'match'
    $parsed.Auto.Candidates | Should -Be @('inno')
    $parsed.Mismatch.Applicability | Should -BeExactly 'mismatch'
    $parsed.Inspect.Result.DisplayName | Should -BeExactly 'WinSCP 6.5.6'
    $parsed.Inspect.Result.DisplayVersion | Should -BeExactly '6.5.6'
    $parsed.Script.Result.EntryPoint | Should -BeExactly '!MAIN'
    $parsed.Script.Result.Disassembly.Length | Should -Be 2048
    $parsed.Script.Result.DisassemblyTruncated | Should -BeTrue

    $actual = [Text.Json.Nodes.JsonNode]::Parse($json)
    $format = [Text.Json.Nodes.JsonNode]::Parse((Invoke-InnoOracle -Action GetFormatInfo -Fixture $fixture))
    $inspect = [Text.Json.Nodes.JsonNode]::Parse((Invoke-InnoOracle -Action GetInfo -Fixture $fixture -Options @{ Architecture = 'x64' }))
    $script = [Text.Json.Nodes.JsonNode]::Parse((Invoke-InnoOracle -Action GetPascalScriptInfo -Fixture $fixture -Options @{ IncludeDisassembly = $true; MaximumDisassemblyCharacters = 2048 }))
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Detect']['Result'], $format) | Should -BeTrue
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['FormatInfo']['Result'], $format) | Should -BeTrue
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Inspect']['Result'], $inspect) | Should -BeTrue
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Script']['Result'], $script) | Should -BeTrue

    $oracleJson = Invoke-InnoOracle -Action Expand -Fixture $fixture -Options @{ DestinationPath = Join-Path $oracle 'payloads'; Name = 'WinSCP.exe'; CollisionAction = 'Rename'; MaximumExpandedBytes = 32MB }
    Assert-InnoPayloadParity -Payloads $parsed.Payloads -OutputRoot $oracle -OracleJson $oracleJson
    $parsed.Payloads | Should -HaveCount 1
    $parsed.Payloads[0].Path | Should -BeExactly 'payloads\WinSCP (1).exe'
    $parsed.Payloads[0].Sha256 | Should -BeExactly 'CF948EAF8429C582636953E8B6B82097C8BB0A55111EC57E5F890E27DBAB70D9'
    Get-Content -LiteralPath (Join-Path $external 'payloads/WinSCP.exe') -Raw | Should -BeExactly 'existing output'
    $parsed.PromptFailure | Should -Match 'noninteractive and does not accept CollisionAction Prompt'
    $parsed.PromptCreatedDirectory | Should -BeFalse
  }

  It 'matches selected payload extraction across relocated Inno 6.7 disk slices' {
    $fixtureRoot = Resolve-DumplingsTestFixturePath 'Builders/Inno/6.7/MultiDisk'
    $files = [ordered]@{
      'inno-multidisk-6.7.exe'    = '0ACE3DFD9067205799F8CF4CC1BC698C54BA41294721C555BABC2117094839DC'
      'inno-multidisk-6.7-1a.bin' = '330DC7949340688360F3E36A494CF8279D42231D7D4ADD56B5F338324B4968D5'
      'inno-multidisk-6.7-1b.bin' = '9D36138793A30C8532F2AD88593FB7665A88083EF23DD7A157AFDC9D9BBC3152'
      'inno-multidisk-6.7-2a.bin' = '3FC047D5E324E5BBD49B8D6C368ED6EBCAC699AC77D61010F80C7BB68E8FF549'
    }
    if ($files.Keys | Where-Object { -not (Test-Path -LiteralPath (Join-Path $fixtureRoot $_) -PathType Leaf) }) {
      Set-ItResult -Skipped -Because "Missing offline multi-disk media in $fixtureRoot"
      return
    }

    $loaderDirectory = New-Item -Path (Join-Path $TestDrive 'loader only') -ItemType Directory
    $external = Join-Path $TestDrive 'multi-disk in-process'
    $mediaDirectory = New-Item -Path (Join-Path $external 'media') -ItemType Directory
    foreach ($file in $files.GetEnumerator()) {
      $source = Join-Path $fixtureRoot $file.Key
      (Get-DumplingsTestFixtureHash -Path $source) | Should -BeExactly $file.Value
      $destination = $file.Key -like '*.bin' ? $mediaDirectory.FullName : $loaderDirectory.FullName
      Copy-Item -LiteralPath $source -Destination $destination
    }

    $fixture = Join-Path $loaderDirectory.FullName 'inno-multidisk-6.7.exe'
    $json = Invoke-InnoPluginProof -Fixture $fixture -WorkDirectory $external -MultiDisk
    $parsed = $json | ConvertFrom-Json -AsHashtable
    $parsed.ChildCreationError | Should -Be 1816
    $parsed.Inspect.Result.UsesExternalDiskSlices | Should -BeTrue
    $parsed.Inspect.Result.SlicesPerDisk | Should -Be 2
    $format = [Text.Json.Nodes.JsonNode]::Parse((Invoke-InnoOracle -Action GetFormatInfo -Fixture $fixture))
    [Text.Json.Nodes.JsonNode]::DeepEquals([Text.Json.Nodes.JsonNode]::Parse($json)['FormatInfo']['Result'], $format) | Should -BeTrue

    $oracle = Join-Path $TestDrive 'multi-disk direct action'
    $oracleJson = Invoke-InnoOracle -Action Expand -Fixture $fixture -Options @{ DestinationPath = Join-Path $oracle 'payloads'; DiskSourcePath = $mediaDirectory.FullName; Name = 'payload.bin'; MaximumExpandedBytes = 32MB }
    Assert-InnoPayloadParity -Payloads $parsed.Payloads -OutputRoot $oracle -OracleJson $oracleJson
    $parsed.Payloads | Should -HaveCount 1
    $parsed.Payloads[0].Length | Should -Be 12000000
    $parsed.Payloads[0].Sha256 | Should -BeExactly '5A8E2B4A1B862AFDE493EBCE8CE78817EF317CE9D4E5979EFB86AA968E26886F'
  }
}
