#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'Toolkit', Justification = 'Pester shares BeforeAll data with It blocks.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'Manifests', Justification = 'Pester shares BeforeAll data with It blocks.')]
param()

Describe 'Standalone Squirrel/Velopack and MSIX/AppX plugins' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Source = Join-Path $Root 'Modules/Dumplings.Plugins'
    . (Join-Path $Source 'Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Toolkit = (& $Build -Destination (Join-Path $TestDrive 'host') -Plugin Installer.Toolkit).FullName
    $Stage = Join-Path $TestDrive 'relocated native packages'
    $Assembly = & $Build -Destination (Join-Path $TestDrive 'assemble') -Plugin Installer.MSIX, Installer.Squirrel
    Move-Item -LiteralPath $Assembly.FullName -Destination $Stage
    $Manifests = @('MSIX', 'Squirrel' | ForEach-Object { "$Stage/Plugins/Installer.$_/Installer.$_.psd1" })

    function Invoke-NativePackageTestChild ([scriptblock]$Check, [string[]]$ArgumentList) {
      Push-Location -LiteralPath $TestDrive
      try {
        $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command $Check -args $ArgumentList
        $LASTEXITCODE | Should -Be 0
        $Output
      } finally { Pop-Location }
    }

    function New-PackageTestZip {
      [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates a synthetic fixture in TestDrive only.')]
      param ([string]$Name, [hashtable]$Entry)

      $Path = Join-Path $TestDrive $Name
      $Zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
      try {
        foreach ($Pair in $Entry.GetEnumerator()) {
          $Writer = [IO.StreamWriter]::new($Zip.CreateEntry($Pair.Key).Open())
          try { $Writer.Write($Pair.Value) } finally { $Writer.Dispose() }
        }
      } finally { $Zip.Dispose() }
      $Path
    }
  }

  It 'contains only the selected package owners and their dependencies, without a worker' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Source -Stage $Stage -Plugin Installer.MSIX, Installer.Squirrel
    Test-Path -LiteralPath "$Stage/Plugins/Installer.ParserWorker" | Should -BeFalse
    foreach ($Manifest in $Manifests) {
      (Import-PowerShellDataFile -LiteralPath $Manifest).FunctionsToExport | Should -BeExactly 'New-NativeInstallerFamilyPlugin'
    }
  }

  It 'reuses the opted-in type metadata within each independently loaded adapter' {
    $tables = foreach ($manifest in $Manifests) {
      $module = Import-Module -Name $manifest -Scope Local -PassThru
      try {
        Mock Invoke-IndependentInstallerCommand -ModuleName $module.Name { $TypeTable }
        $a = & $module.ExportedCommands['New-NativeInstallerFamilyPlugin']
        $b = & $module.ExportedCommands['New-NativeInstallerFamilyPlugin']
        $first = & $a.Operations.Inspect $manifest @{}
        $second = & $b.Operations.Inspect $manifest @{}
        $first | Should -BeOfType ([Management.Automation.Runspaces.TypeTable])
        [object]::ReferenceEquals($first, $second) | Should -BeTrue
        $first
      } finally { Remove-Module -ModuleInfo $module }
    }
    [object]::ReferenceEquals($tables[0], $tables[1]) | Should -BeFalse
  }

  It 'declines invalid archives, ordinary ZIPs, marker-only OPC, and unwrapped NuGet packages' {
    $Plain = New-PackageTestZip -Name 'ordinary.msix' -Entry @{ 'readme.txt' = 'not a package' }
    $Markers = New-PackageTestZip -Name 'markers.appx' -Entry @{
      '[Content_Types].xml' = '<Types/>'
      'AppxBlockMap.xml'    = '<BlockMap/>'
      'AppxManifest.xml'    = '<Package><Identity Name="Not.AppX" Publisher="CN=Fake" Version="1.0.0.0"/></Package>'
    }
    $Nupkg = New-PackageTestZip -Name 'NotASetup.nupkg' -Entry @{
      'NotASetup.nuspec' = '<package><metadata><id>NotASetup</id><version>1.2.3</version></metadata></package>'
    }
    $Truncated = Join-Path $TestDrive 'truncated.msix'
    [IO.File]::WriteAllBytes($Truncated, [Convert]::FromHexString('504B0304'))
    $Output = Invoke-NativePackageTestChild -Check {
      param($Toolkit, $MsixManifest, $SquirrelManifest, $Plain, $Markers, $Nupkg, $Truncated)
      $ErrorActionPreference = 'Stop'
      $null = & "$Toolkit/Import-Plugins.ps1"
      $Registry = New-InstallerFamilyRegistry -Plugin @(
        Import-InstallerFamilyPlugin -Path $MsixManifest
        Import-InstallerFamilyPlugin -Path $SquirrelManifest
      )
      foreach ($Path in $Plain, $Markers, $Nupkg, $Truncated) {
        $Reply = Invoke-InstallerFamilyOperation -Path $Path -Registry $Registry -Operation Detect
        if ($Reply.Applicability -cne 'mismatch' -or $Reply.Candidates.Count -ne 0 -or $Reply.Evidence.Count -ne 2) {
          throw "Expected both families to decline '$Path'."
        }
      }
      'ok'
    } -ArgumentList (@($Toolkit) + $Manifests + @($Plain, $Markers, $Nupkg, $Truncated))
    $Output | Should -BeExactly 'ok'
  }

  It 'matches native inspection for <Fixture>' -ForEach @(
    @{ Fixture = 'LegacyTestApp-SquirrelWinV2-Setup.exe'; Module = 'Squirrel'; Alias = 'Squirrel/Velopack'; Family = 'squirrel'; Field = 'DetectionRoute'; Expected = 'SquirrelPeResource'; Hash = '349509CC90E0797F2665EAED4571593767359A3FA19767D1B755565D17D7E626' }
    @{ Fixture = 'LegacyTestApp-Velopack1298-Setup.exe'; Module = 'Squirrel'; Alias = 'velopack'; Family = 'squirrel'; Field = 'LauncherGeneration'; Expected = 'Velopack'; Hash = 'FCA012FEB5482751B24758DB9A79C00FC48B4B3D989FEC4CD6A4BC80545BE626' }
    @{ Fixture = 'Lamina_11.28000.16.0_x64.msix'; Module = 'MSIX'; Alias = 'appx'; Family = 'msix'; Field = 'PackageKind'; Expected = 'Package'; Hash = '05E143326089C6FCDBB3A061059720BC7CC6B9D860E897FAFA3584531BE98710'; RenameToZip = $true }
    @{ Fixture = 'XmlNotepadPackage_2.9.0.17_AnyCPU.msixbundle'; Module = 'MSIX'; Alias = 'msixbundle'; Family = 'msix'; Field = 'DiagnosticMessage'; Expected = 'The AppxSignature.p7x file does not exist in the package'; Hash = 'F7F9AA72597AD7FF4C7ECBF3A9ABC0072180357E36581869E2758477FFDA921C' }
  ) {
    $Path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath -Name $Fixture)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Path"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Path) | Should -BeExactly $Hash
    if ($RenameToZip) { $Path = (Copy-Item -LiteralPath $Path -Destination (Join-Path $TestDrive 'Lamina archive.zip') -PassThru).FullName }

    $Direct = Invoke-NativePackageTestChild -Check {
      param($Source, $Module, $Path)
      $ErrorActionPreference = 'Stop'
      $Id = "Installer.$Module"
      $Sources = & (Join-Path $Source '../../Conformance/flat-plugins/Support/Get-StageCheckoutSources.ps1') -Manifest "$Id.psd1" -PackageRoot $Source
      $Manifest = Import-PowerShellDataFile -LiteralPath $Sources["$Id.psd1"]
      $Parser = $Manifest.PrivateData.NativeParser
      foreach ($Import in $Parser.Imports) { Import-Module $Sources[$Import] -DisableNameChecking }
      $Native = Import-Module $Sources["Libraries/Installers/$Module.psm1"] -PassThru -DisableNameChecking
      $Result = try { & $Native.ExportedFunctions[$Parser.Inspect] -Path $Path }
      catch { @{ DiagnosticMessage = $_.Exception.Message } }
      $Result | ConvertTo-Json -Depth 45 -Compress
    } -ArgumentList $Source, $Module, $Path
    $Relocated = Invoke-NativePackageTestChild -Check {
      param($Toolkit, $MsixManifest, $SquirrelManifest, $Path, $Family, $Alias)
      $ErrorActionPreference = 'Stop'
      $null = & "$Toolkit/Import-Plugins.ps1"
      $Registry = New-InstallerFamilyRegistry -Plugin @(
        Import-InstallerFamilyPlugin -Path $MsixManifest
        Import-InstallerFamilyPlugin -Path $SquirrelManifest
      )
      $Detected = Invoke-InstallerFamilyOperation -Path $Path -Registry $Registry -Operation Detect
      if ($Detected.Family -cne $Family -or $Detected.Applicability -cne 'match' -or $Detected.Candidates.Count -ne 1) {
        throw "Expected exactly one detected family: $Family."
      }
      $Reply = Invoke-InstallerFamilyOperation -Path $Path -Registry $Registry -Family $Alias -Operation Inspect
      if ($Reply.Family -cne $Family) { throw "Named inspection did not select $Family." }
      if (Get-Module -All -Name Squirrel, MSIX, PackageModule, InstallerParsers, InstallerBridge) { throw 'A parser or worker leaked into the host.' }
      if ($Registry.ByName[$Alias].Operations.Contains('Expand')) { throw 'The metadata-only family advertised extraction.' }
      $Result = if ($Reply.DiagnosticKind -ceq 'Incomplete' -and !$Reply.Result) {
        @{ DiagnosticMessage = $Reply.DiagnosticMessage }
      } elseif (!$Reply.DiagnosticKind -and $Reply.Result) {
        $Reply.Result
      } else {
        throw "Unexpected inspection outcome: $($Reply.DiagnosticKind): $($Reply.DiagnosticMessage)"
      }
      $Result | ConvertTo-Json -Depth 45 -Compress
    } -ArgumentList (@($Toolkit) + $Manifests + @($Path, $Family, $Alias))
    $Parsed = $Relocated | ConvertFrom-Json -AsHashtable
    if ($Field -eq 'DiagnosticMessage') {
      $NativeMessage = ($Direct | ConvertFrom-Json -AsHashtable).DiagnosticMessage
      $NativeMessage | Should -BeExactly $Expected
      $Parsed.DiagnosticMessage | Should -BeLike "*$NativeMessage*" -Because 'registry inspection must preserve the native failure through the runspace wrapper'
      return
    }
    [Text.Json.Nodes.JsonNode]::DeepEquals(
      [Text.Json.Nodes.JsonNode]::Parse($Direct),
      [Text.Json.Nodes.JsonNode]::Parse($Relocated)
    ) | Should -BeTrue -Because "$Fixture must preserve native metadata"
    $Parsed[$Field] | Should -BeExactly $Expected
  }
}
