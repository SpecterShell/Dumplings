#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Preset-backed Inno, Qt Installer Framework, and Setup Factory families' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Plugins = 'Installer.Toolkit', 'Installer.Inno.InProcess', 'Installer.QtInstallerFramework.InProcess', 'Installer.SetupFactory.InProcess'
    $DirectStage = (& $Build -Destination (Join-Path $TestDrive 'direct stage') -Plugin $Plugins -IncludeCore).FullName
    $Rows = @(
      @{ name = 'Installer.Toolkit' }
      @{ id = 'inno'; name = 'Installer.Inno.InProcess' }
      @{ id = 'qt'; name = 'Installer.QtInstallerFramework.InProcess' }
      @{ id = 'setup'; name = 'Installer.SetupFactory.InProcess' }
    )
    $Preset = & "$Repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$TestDrive/optional-families.yaml" -Store @{ installed = $DirectStage } -Row $Rows

    function Invoke-FamilyCheck ([string]$Stage, [hashtable]$InputData) {
      $PSNativeCommandUseErrorActionPreference = $false
      $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
        param($Stage, $Preset, $InputJson)
        $ErrorActionPreference = 'Stop'
        $ProgressPreference = 'SilentlyContinue'
        $Case = ConvertFrom-Json -InputObject $InputJson -AsHashtable
        $Default = @(& (Join-Path $Stage 'Import-Plugins.ps1') -Runtime)
        if ($Default.Count -or (Get-EnabledInstallerFamilyRegistry).Plugins.Count) { throw 'Installing a plugin registered it without a preset.' }
        Import-Module powershell-yaml -RequiredVersion 0.4.12 -ErrorAction Stop
        $Plan = Get-DumplingsPluginLoadPlan -Path $Preset
        $null = . Import-DumplingsPluginLoadPlan -Plan $Plan -PassThru
        $Registry = Get-EnabledInstallerFamilyRegistry
        $Result = @{
          RegisteredIds = @($Registry.Plugins.Id | Sort-Object)
        }
        if ($Case.Damaged) {
          $Result.Mismatch = Invoke-InstallerFamilyOperation $Case.Mismatch -Registry $Registry -Operation Detect
          $Result.Failure = try {
            Invoke-InstallerFamilyOperation $Case.Damaged -Registry $Registry -Family $Case.Alias -Operation Detect
          } catch {
            $_.Exception.Message
          }
        }
        if ($Case.Fixture) {
          $Arguments = @{ Path = $Case.Fixture; Registry = $Registry; Family = $Case.Alias }
          $Result.Auto = (Invoke-InstallerFamilyOperation $Case.Fixture -Registry $Registry -Operation Detect).Candidates
          $Result.Detect = Invoke-InstallerFamilyOperation @Arguments -Operation Detect
          $Result.Inspect = Invoke-InstallerFamilyOperation @Arguments -Operation Inspect
          if ($Case.HasFormatInfo) { $Result.FormatInfo = Invoke-InstallerFamilyOperation @Arguments -Operation FormatInfo }
          if ($Case.Script) {
            $Result.Script = Invoke-InstallerFamilyOperation @Arguments -Operation Script -Options @{
              IncludeDisassembly = $true; MaximumDisassemblyCharacters = 2048
            }
          }

          $ExtractOptions = @{ DestinationPath = $Case.Destination; Name = $Case.Selector; MaximumExpandedBytes = 64MB }
          $null = [IO.Directory]::CreateDirectory($Case.Destination)
          $null = Invoke-InstallerFamilyOperation @Arguments -Operation Expand -Options $ExtractOptions
          $Expanded = Invoke-InstallerFamilyOperation @Arguments -Operation Expand -Options $ExtractOptions
          $Result.Returned = @($Expanded.Result | ForEach-Object {
              @{ Type = $_.GetType().Name; Path = [IO.Path]::GetRelativePath($Case.Destination, $(if ($_ -is [string]) { $_ } else { $_.FullName })) }
            })
          $Result.Payload = @(Get-ChildItem -LiteralPath $Case.Destination -Recurse -File | Sort-Object FullName | ForEach-Object {
              @{ Path = [IO.Path]::GetRelativePath($Case.Destination, $_.FullName); Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
            })
        }
        $Result.WorkerModules = @(Get-Module -All | Where-Object { $_.Path -match '[\\/](?:Installer\.ParserWorker|InstallerParsers|PackageModule)[\\/]' } | ForEach-Object Path)
        Disable-InstallerParserPreset
        $Result.RemainingCount = (Get-EnabledInstallerFamilyRegistry).Plugins.Count
        $Result | ConvertTo-Json -Depth 80 -Compress
      } -args $Stage, $Preset, (ConvertTo-Json -InputObject $InputData -Compress) 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      , ([Text.Json.Nodes.JsonNode]::Parse(($Output -join "`n")))
    }

    $Mismatch = Join-Path $TestDrive 'unrelated.exe'
    Set-Content -LiteralPath $Mismatch -Value 'Not an installer.'
    $Damaged = @{}
    $Inno = [byte[]]::new(60)
    [Text.Encoding]::ASCII.GetBytes('Inno').CopyTo($Inno, 48)
    [BitConverter]::GetBytes([uint32]128).CopyTo($Inno, 52)
    [BitConverter]::GetBytes([uint32]::MaxValue -bxor [uint32]128).CopyTo($Inno, 56)
    $Setup = [byte[]]::new(34)
    [Convert]::FromHexString('E0E0E1E1E2E2E3E3E4E4E5E5E6E6E7E7').CopyTo($Setup, 0)
    foreach ($Entry in @{
        'InnoSetup'    = $Inno
        'QtIFW'        = [Convert]::FromHexString('F868D6991C0A63C2')
        'SetupFactory' = $Setup
      }.GetEnumerator()) {
      $Damaged[$Entry.Key] = Join-Path $TestDrive "damaged $($Entry.Key).exe"
      [IO.File]::WriteAllBytes($Damaged[$Entry.Key], $Entry.Value)
    }
  }

  It 'recognizes <FixtureName> by alias and automatically, and extracts a payload through its preset' -ForEach @(
    @{ Id = 'inno'; Alias = 'InnoSetup'; FixtureName = 'winscp-6.5.6-setup.exe'; Selector = 'WinSCP.exe'; HasFormatInfo = $true; Script = $true; Sha256 = '4488C493BAFCA6AF4E7AE54ED39CB71479E65DC192C4D1A471647BF9CB9D6DB0' }
    @{ Id = 'qt-installer-framework'; Alias = 'QtIFW'; FixtureName = 'qt-ifw-1.5.0.exe'; Selector = 'binarycreator.exe'; HasFormatInfo = $true; Sha256 = '4624E0569113A86C246BA313F97675EC4BDE301D18F5B056DD2719456728B6D9' }
    @{ Id = 'setup-factory'; Alias = 'SetupFactory'; FixtureName = 'OutCALL-2.0.exe'; Selector = 'icudt53.dll'; Sha256 = '31E0D2F4C0D4C5104F6074BC29C035DAB85CECED07E762185113B4B82BF7A919' }
  ) {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $FixtureName)
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Sha256
    $InputData = @{ Fixture = $Fixture; Alias = $Alias; Selector = $Selector; HasFormatInfo = $HasFormatInfo; Script = $Script }
    $InputData.Destination = Join-Path $TestDrive "$Id direct payload"
    $Direct = Invoke-FamilyCheck $DirectStage $InputData

    $Direct['RegisteredIds'].ToJsonString() | Should -BeExactly '["inno","qt-installer-framework","setup-factory"]'
    $Direct['WorkerModules'].Count | Should -Be 0
    $Direct['RemainingCount'].GetValue[int]() | Should -Be 0
    $Direct['Auto'].ToJsonString() | Should -BeExactly ('["' + $Id + '"]')
    $Direct['Detect']['Family'].GetValue[string]() | Should -BeExactly $Id
    $Direct['Detect']['Applicability'].GetValue[string]() | Should -BeExactly 'match'
    $Direct['Inspect']['DiagnosticKind'] | Should -BeNullOrEmpty
    $Direct['Inspect']['Result'] | Should -Not -BeNullOrEmpty
    if ($HasFormatInfo) { $Direct['FormatInfo']['Result'] | Should -Not -BeNullOrEmpty }
    if ($Script) { $Direct['Script']['Result'] | Should -Not -BeNullOrEmpty }
    $Direct['Payload'].Count | Should -Be 2
    $Direct['Payload'][0]['Sha256'].GetValue[string]() | Should -BeExactly ($Direct['Payload'][1]['Sha256'].GetValue[string]())
  }

  It 'distinguishes unrelated bytes from a recognized but damaged <Alias> installer' -ForEach @(
    @{ Alias = 'InnoSetup'; Expected = 'The legacy Inno Setup offset table is outside the installer' }
    @{ Alias = 'QtIFW'; Expected = 'Qt Installer Framework trailer is truncated' }
    @{ Alias = 'SetupFactory'; Expected = 'The embedded Setup Factory runtime size is invalid' }
  ) {
    $Actual = Invoke-FamilyCheck $DirectStage @{ Alias = $Alias; Mismatch = $Mismatch; Damaged = $Damaged[$Alias] }
    $Actual['Mismatch']['Applicability'].GetValue[string]() | Should -BeExactly 'mismatch'
    $Actual['Mismatch']['Evidence'].Count | Should -Be 3
    $Actual['Failure'].ToJsonString() | Should -Match ([regex]::Escape($Expected))
  }

  It 'requires a preset for optional families in the standalone toolkit CLI' {
    $Cli = Join-Path $Repo 'Toolkits/installer/Invoke-DumplingsInstaller.ps1'
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $Run = @('-NoProfile', '-NonInteractive', '-WorkingDirectory', $TestDrive, '-File', $Cli, '-StageRoot', $DirectStage)
    $PSNativeCommandUseErrorActionPreference = $false
    $Output = & $Pwsh @Run -Plugin Installer.Inno.InProcess 2>&1
    $LASTEXITCODE | Should -Be 1
    ($Output -join "`n") | Should -Match 'preset passed to PresetPath'
    $Output = & $Pwsh @Run 2>&1
    $LASTEXITCODE | Should -Be 1
    ($Output -join "`n") | Should -Match 'require PresetPath'
    $Run += @('-PresetPath', $Preset)
    $Output = & $Pwsh @Run 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Families = ($Output | ConvertFrom-Json).Families
    $Families.Id | Should -Be @('inno', 'qt-installer-framework', 'setup-factory')
    $Families[0].Operations | Should -Be @('Detect', 'Expand', 'FormatInfo', 'Inspect', 'Script')
    $Families[1].Operations | Should -Be @('Detect', 'Expand', 'FormatInfo', 'Inspect')
    $Families[2].Operations | Should -Be @('Detect', 'Expand', 'Inspect')

    $Output = & $Pwsh @Run -Operation Detect -Family QtIFW -Path $Mismatch 2>&1
    $LASTEXITCODE | Should -Be 2 -Because ($Output -join "`n")
    ($Output | ConvertFrom-Json).Applicability | Should -BeExactly 'mismatch'
    $Output = & $Pwsh @Run -Operation Detect -Family QtIFW -Path $Damaged['QtIFW'] 2>&1
    $LASTEXITCODE | Should -Be 1
    ($Output -join "`n") | Should -Match 'Qt Installer Framework trailer is truncated'
  }
}
