#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Direct installer bridge actions' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Plugins = Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins'
    Import-Module (Join-Path $Plugins 'Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1')
    Import-Module (Join-Path $Plugins 'Installer.ParserBridge/Libraries/Infrastructure/InstallerBridge.psm1')
    $Ids = 'AdvancedInstaller', 'Inno', 'NSIS', 'QtInstallerFramework', 'SetupFactory'
    $Families = @{}
    foreach ($Id in $Ids) {
      $Plugin = "Installer.$Id.InProcess"
      $Manifest = Join-Path $Plugins "$Plugin/$Plugin.psd1"
      $Families[$Id] = Import-InstallerFamilyPlugin -Path $Manifest -Service @{
        'advanced-installer-msi' = { throw 'Direct actions must not call the Selected-Msi service.' }
      }
    }
    $Registry = New-InstallerFamilyRegistry -Plugin @($Families.Values)
    Mock Get-EnabledInstallerFamilyRegistry -ModuleName InstallerBridge { $Registry }
    $Mismatch = Join-Path $TestDrive 'unrelated.exe'
    [IO.File]::WriteAllBytes($Mismatch, [byte[]]::new(64))

    function Get-DirectActionFixture ([string]$Name, [string]$Sha256) {
      $Path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $Name)
      if (Test-Path -LiteralPath $Path -PathType Leaf) {
        (Get-DumplingsTestFixtureHash -Path $Path) | Should -BeExactly $Sha256
        $Path
      }
    }
  }

  It 'dispatches only named actions in <Family> and rejects interactive expansion' -ForEach @(
    @{ Family = 'AdvancedInstaller' }; @{ Family = 'Inno' }; @{ Family = 'NSIS' }
    @{ Family = 'QtInstallerFramework' }; @{ Family = 'SetupFactory' }
  ) {
    $Invoke = $Families[$Family].InvokeAction
    $Invoke | Should -BeOfType ([scriptblock])
    $Arguments = @{ Path = $Mismatch }
    $Probe = & $Invoke Probe $Arguments
    $Probe.Applicability | Should -BeExactly 'mismatch'
    { & $Invoke "$Family.Probe" $Arguments } | Should -Throw '*Unsupported*action*'
    { & $Invoke Expand @{ Path = $Mismatch; CollisionAction = 'Prompt' } } | Should -Throw '*noninteractive*Prompt*'
    $Arguments.Count | Should -Be 1
  }

  It 'decodes NSIS context JSON and returns extracted paths, not FileInfo objects' {
    $Path = Get-DirectActionFixture 'BongoCat_1.1.0_x64-setup.exe' 'C83F2963CB38056273AA98731704C8DA650A4BB5BEBE4262B4887BA2DB76A935'
    if (!$Path) { Set-ItResult -Skipped -Because 'BongoCat is absent from the offline fixture cache.'; return }
    $Invoke = $Families.NSIS.InvokeAction
    $Options = @{
      Path = $Path; Architecture = 'x64'; Scope = 'user'; EnvironmentJson = '{"TEMP":"C:\\Temp"}'
      FileSystemJson = '{}'; FileSystemComplete = $true; CommandLine = '/S'; AnsiCodePage = 1252
    }
    (& $Invoke GetInfo $Options).InstallerType | Should -BeExactly 'nullsoft'
    { & $Invoke GetInfo @{ Path = $Path; EnvironmentJson = '{invalid' } } | Should -Throw
    $Options.EnvironmentJson | Should -BeExactly '{"TEMP":"C:\\Temp"}'
    $Options.ContainsKey('Environment') | Should -BeFalse
    $Destination = Join-Path $TestDrive 'nsis payload'
    $Extract = @{ Path = $Path; DestinationPath = $Destination; Name = 'bongo-cat.exe'; MaximumExpandedBytes = 32MB }
    $Files = @(Invoke-InstallerBridgeCommand -Action NSIS.Expand -Argument ($Extract + @{ CollisionAction = 'Prompt' }))
    $Files | Should -HaveCount 1
    $Files[0] | Should -BeOfType ([string])
    [IO.Path]::GetFileName($Files[0]) | Should -BeExactly 'bongo-cat.exe'
    Test-Path -LiteralPath $Files[0] -PathType Leaf | Should -BeTrue
    @(& $Invoke Expand ($Extract + @{ CollisionAction = 'Skip' })) | Should -HaveCount 0
  }

  It 'passes Inno script options and returns absolute selected payload paths' {
    $Path = Get-DirectActionFixture 'winscp-6.5.6-setup.exe' '4488C493BAFCA6AF4E7AE54ED39CB71479E65DC192C4D1A471647BF9CB9D6DB0'
    if (!$Path) { Set-ItResult -Skipped -Because 'WinSCP is absent from the offline fixture cache.'; return }
    $Invoke = $Families.Inno.InvokeAction
    (& $Invoke GetInfo @{ Path = $Path; Architecture = 'x64' }).DisplayName | Should -Match 'WinSCP'
    $Script = & $Invoke GetPascalScriptInfo @{ Path = $Path; IncludeDisassembly = $true; MaximumDisassemblyCharacters = 2048 }
    $Script | Should -Not -BeNullOrEmpty
    Push-Location -LiteralPath $TestDrive
    try {
      $Files = @(Invoke-InstallerBridgeCommand -Action Inno.Expand -Argument @{
          Path = $Path; DestinationPath = 'inno payload'; Name = 'WinSCP.exe'; MaximumExpandedBytes = 64MB; CollisionAction = 'Prompt'
        })
    } finally { Pop-Location }
    $Files | Should -HaveCount 1
    $Files[0] | Should -BeOfType ([string])
    [IO.Path]::GetRelativePath((Join-Path $TestDrive 'inno payload'), $Files[0]) | Should -Not -Match '^\.\.'
    [IO.Path]::GetFileName($Files[0]) | Should -BeExactly 'WinSCP.exe'
    Test-Path -LiteralPath $Files[0] -PathType Leaf | Should -BeTrue
  }

  It 'keeps Advanced Installer expansion a directory result and extracts the selected MSI' {
    $ZipPath = Get-DirectActionFixture 'AccountResetInstaller.zip' 'E1E2E1391F6EE398FDE9C1F9282EA1F97E2E51E26E5CACFF31FAFA1174DEAD27'
    if (!$ZipPath) { Set-ItResult -Skipped -Because 'Cjwdev is absent from the offline fixture cache.'; return }
    $Path = Join-Path $TestDrive 'AccountResetInstaller.exe'
    $Zip = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try { [IO.Compression.ZipFileExtensions]::ExtractToFile($Zip.GetEntry('AccountResetInstaller.exe'), $Path) }
    finally { $Zip.Dispose() }
    $Invoke = $Families.AdvancedInstaller.InvokeAction
    (& $Invoke Probe @{ Path = $Path }).Applicability | Should -BeExactly 'match'
    (& $Invoke GetInfo @{ Path = $Path }).ConfigurationEntry | Should -BeExactly 'AccountResetInstaller.ini'
    $Destination = Join-Path $TestDrive 'advanced installer payload'
    $Name = 'AccountResetInstaller.x64.msi'
    $Result = Invoke-InstallerBridgeCommand -Action AdvancedInstaller.Expand -Argument @{
      Path = $Path; DestinationPath = $Destination; Name = $Name; CollisionAction = 'Prompt'
    }
    $Result | Should -BeOfType ([string])
    $Result | Should -BeExactly $Destination
    (Get-DumplingsTestFixtureHash -Path (Join-Path $Result $Name)) | Should -BeExactly 'B91113D02CEB6C94CF7EF4059183D6923199EDA82885692B2C8A204E60BF1818'
    @(Get-ChildItem -LiteralPath $Result -File).Count | Should -Be 1
  }

  It 'keeps Qt IFW expansion a directory result and applies the selection' {
    $Path = Get-DirectActionFixture 'qt-ifw-1.5.0.exe' '4624E0569113A86C246BA313F97675EC4BDE301D18F5B056DD2719456728B6D9'
    if (!$Path) { Set-ItResult -Skipped -Because 'Qt IFW is absent from the offline fixture cache.'; return }
    $Invoke = $Families.QtInstallerFramework.InvokeAction
    (& $Invoke GetFormatInfo @{ Path = $Path }).IsSupported | Should -BeTrue
    $Destination = Join-Path $TestDrive 'qt payload'
    $Result = Invoke-InstallerBridgeCommand -Action QtInstallerFramework.Expand -Argument @{
      Path = $Path; DestinationPath = $Destination; Name = 'binarycreator.exe'; MaximumExpandedBytes = 64MB; CollisionAction = 'Prompt'
    }
    $Result | Should -BeOfType ([string])
    $Result | Should -BeExactly $Destination
    @(Get-ChildItem -LiteralPath $Result -Recurse -File -Filter 'binarycreator.exe').Count | Should -Be 1

    $Archive = Join-Path $TestDrive 'external package.zip'
    $Zip = [IO.Compression.ZipFile]::Open($Archive, [IO.Compression.ZipArchiveMode]::Create)
    try {
      $Writer = [IO.StreamWriter]::new($Zip.CreateEntry('external marker.txt').Open())
      try { $Writer.Write('direct package evidence') } finally { $Writer.Dispose() }
    } finally { $Zip.Dispose() }
    Push-Location -LiteralPath $TestDrive
    try {
      $External = & $Invoke Expand @{
        Path = $Path; DestinationPath = 'qt external'; Name = 'external marker.txt'; PackagePath = @('external package.zip')
      }
    } finally { Pop-Location }
    $Marker = @(Get-ChildItem -LiteralPath $External -Recurse -File -Filter 'external marker.txt')
    $Marker | Should -HaveCount 1
    [IO.File]::ReadAllText($Marker[0].FullName) | Should -BeExactly 'direct package evidence'
  }

  It 'preserves Setup Factory raw-entry selection and a multi-path result' {
    $Path = Get-DirectActionFixture 'OutCALL-2.0.exe' '31E0D2F4C0D4C5104F6074BC29C035DAB85CECED07E762185113B4B82BF7A919'
    if (!$Path) { Set-ItResult -Skipped -Because 'OutCALL is absent from the offline fixture cache.'; return }
    $Invoke = $Families.SetupFactory.InvokeAction
    (& $Invoke GetInfo @{ Path = $Path }).DisplayName | Should -Match 'OutCALL'
    $Destination = Join-Path $TestDrive 'setup factory raw'
    $Files = @(Invoke-InstallerBridgeCommand -Action SetupFactory.Expand -Argument @{
        Path = $Path; DestinationPath = $Destination; Name = 'irsetup.*'; RawEntries = $true; CollisionAction = 'Prompt'
      })
    $Files | Should -HaveCount 2
    foreach ($File in $Files) {
      $File | Should -BeOfType ([string])
      Test-Path -LiteralPath $File -PathType Leaf | Should -BeTrue
    }
    @($Files.ForEach({ [IO.Path]::GetFileName($_) }) | Sort-Object) | Should -Be @('irsetup.dat', 'irsetup.exe')
  }
}
