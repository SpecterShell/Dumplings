#Requires -Version 7.4

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Mode', Justification = 'Pester passes the container parameter into BeforeDiscovery.')]
param([ValidateSet('Legacy', 'Plugin')][string[]]$Mode = @('Legacy', 'Plugin'))

BeforeDiscovery {
  $pack = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'cases.v1.json') -Raw | ConvertFrom-Json -AsHashtable
  if ($pack.contractVersion -ne 1) { throw "Unsupported installer case version: $($pack.contractVersion)" }
  $script:installerFixtures = foreach ($target in $Mode) {
    foreach ($item in $pack.fixtures) { @{ fixture = $item; target = $target } }
  }
}

Describe 'Installer oracle (<target>): <fixture.id>' -ForEach $script:installerFixtures -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $module = Join-Path $repo 'Modules/Dumplings.Plugins'
    . (Join-Path $module 'Tests/Support/TestFixture.ps1')

    function Assert-FileIdentity ($path, $identity) {
      (Get-Item -LiteralPath $path -ErrorAction Stop).Length | Should -Be $identity.length -Because $path
      (Get-DumplingsTestFixtureHash -Path $path) | Should -BeExactly $identity.sha256 -Because $path
    }

    function Assert-FieldSubset ($actual, $fields) {
      foreach ($key in $fields.Keys) {
        $property = $actual.PSObject.Properties[$key]
        $property | Should -Not -BeNullOrEmpty -Because "field '$key' must be present, even when null"
        # Compare JSON values so null, [], false and their string spellings stay distinct.
        (ConvertTo-Json -InputObject $property.Value -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $fields[$key] -Compress) -Because $key
      }
    }

    function Invoke-PluginCheck ($operation, $family, $options = @{}, [switch]$Auto, [switch]$Mismatch) {
      $arguments = @{ Path = $installer; Operation = $operation; Options = $options }
      if (-not $Auto) { $arguments.Family = $family }
      $record = Invoke-InstallerFamilyOperation @arguments
      $record.DiagnosticKind | Should -BeNullOrEmpty
      if ($Mismatch) {
        $record.Family | Should -BeNullOrEmpty
        $record.Applicability | Should -BeExactly 'mismatch'
        $record.Candidates | Should -HaveCount 0
      } else {
        $record.Family | Should -BeExactly $family
        $record.Applicability | Should -BeExactly 'match'
        $record.Candidates | Should -HaveCount 1
        $record.Candidates[0] | Should -BeExactly $family
      }
      return $record.Result
    }

    $source = $fixture.input
    $missing = $false
    if ($source.Contains('hex')) {
      $installer = Join-Path $TestDrive 'marker.exe'
      [IO.File]::WriteAllBytes($installer, [Convert]::FromHexString($source.hex))
    } else {
      $installer = Resolve-DumplingsTestFixturePath $source.cachePath
      $missing = -not (Test-Path -LiteralPath $installer -ErrorAction Stop)
      if (-not $missing) {
        Assert-FileIdentity $installer $source
        if ($source.zipMember) {
          $zip = [IO.Compression.ZipFile]::OpenRead($installer)
          try {
            $member = $zip.GetEntry($source.zipMember.name)
            $installer = Join-Path $TestDrive 'outer.exe'
            [IO.Compression.ZipFileExtensions]::ExtractToFile($member, $installer)
          } finally {
            $zip.Dispose()
          }
          Assert-FileIdentity $installer $source.zipMember
        }
      }
    }
    if (-not $missing) {
      Import-Module (Join-Path $repo 'Core/Libraries/PluginStore.psm1') -ErrorAction Stop
      $rows = @(
        @{ name = 'WinGet.Analysis' }
        @{ name = 'Installer.NSIS' }
        @{ name = 'Installer.NSIS.InProcess' }
        @{ name = 'Installer.AdvancedInstaller' }
        @{ name = 'Installer.AdvancedInstaller.InProcess'; bind = @{ 'advanced-installer-msi' = 'Installer.AdvancedInstaller' } }
      )
      $preset = & (Join-Path $repo 'Utilities/Testing/New-DumplingsTestPreset.ps1') -Path (Join-Path $TestDrive 'Oracle.yaml') -Store @{ checkout = $module } -Row $rows
      $plan = Get-DumplingsPluginLoadPlan -Path $preset
      $loaded = . Import-DumplingsPluginLoadPlan -Plan $plan -PassThru
    }
  }

  AfterAll {
    if ($loaded.InstallerPresetEnabled) { Disable-InstallerParserPreset }
  }

  It '<label>' -Tag $fixture.id -ForEach @($fixture.checks | ForEach-Object {
      @{ check = $_; label = (@($_.operation, $_.architecture) -ne $null) -join ' ' }
    }) {
    if ($missing) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $installer"
      return
    }
    switch ($check.operation) {
      'auto.detect' {
        if ($target -eq 'Plugin') {
          $family = switch ($check.expected.Family) {
            'NSIS/Nullsoft' { 'nsis' }
            'Advanced Installer' { 'advanced-installer' }
            default { throw "Unknown golden family: $($check.expected.Family)" }
          }
          $options = $family -eq 'nsis' ? @{ FileSystemComplete = $true } : @{}
          Assert-FieldSubset (Invoke-PluginCheck Inspect $family -Options $options -Auto) $check.expected
          return
        }
        # Trust-chain lookup can contact a CA. Signer identity is outside these cases.
        Mock Get-AuthenticodeSignature -ModuleName InstallerAnalyzer { [pscustomobject]@{ SignerCertificate = $null } }
        $analysis = Get-InstallerAnalysis -Path $installer
        @($analysis.DetectedFamilies.Family) | Should -Contain $check.expected.Family
        $success = @($analysis.ParserResults | Where-Object Success)
        $success.Count | Should -Be 1
        Assert-FieldSubset $success[0].Result $check.expected
      }
      'nsis.inspect' {
        $info = if ($target -eq 'Plugin') { Invoke-PluginCheck Inspect nsis } else { Get-NSISInfo -Path $installer }
        Assert-FieldSubset $info $check.expected
      }
      'nsis.switches' {
        $info = if ($target -eq 'Plugin') { Invoke-PluginCheck Switches nsis } else { Get-NSISInstallerSwitchInfo -Path $installer }
        Assert-FieldSubset $info $check.expected
        $info.RejectedSwitchCandidates.Switch | Should -Contain $check.rejectedSwitch
      }
      'advanced-installer.probe' {
        $info = if ($target -eq 'Plugin') { Invoke-PluginCheck Detect advanced-installer -Mismatch } else { Get-AdvancedInstallerFormatInfo -Path $installer }
        Assert-FieldSubset $info $check.expected
      }
      'advanced-installer.inspect' {
        $outer = if ($target -eq 'Plugin') { Invoke-PluginCheck Inspect advanced-installer } else { Get-AdvancedInstallerInfo -Path $installer }
        Assert-FieldSubset $outer $check.expected
        Assert-FieldSubset $outer.MsiPayloadSelection $check.selection
      }
      'advanced-installer.selected-msi' {
        Mock New-TempFolder -ModuleName AdvancedInstaller {
          (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString()))).FullName
        }
        $selectMsi = if ($target -eq 'Plugin') {
          { Invoke-PluginCheck Selected-Msi advanced-installer -Options @{ Architecture = $check.architecture } }
        } else {
          $outer = Get-AdvancedInstallerInfo -Path $installer
          { Get-AdvancedInstallerMsiInfo -Installer $outer -Architecture $check.architecture }
        }
        if ($check.error) {
          $selectMsi | Should -Throw -ExpectedMessage $check.error
          return
        }
        $msi = & $selectMsi
        Assert-FieldSubset $msi $check.expected
        Assert-FieldSubset $msi $fixture.selectedMsiIdentity
        $destination = Join-Path $TestDrive $check.architecture
        $options = @{ Name = $msi.SelectedMsiPath; DestinationPath = $destination; CollisionAction = 'Error' }
        if ($target -eq 'Plugin') {
          $null = Invoke-PluginCheck Expand advanced-installer -Options $options
        } else {
          $null = Expand-AdvancedInstaller -Installer $outer @options
        }
        $files = @(Get-ChildItem -LiteralPath $destination -Recurse -File)
        $files.Count | Should -Be 1
        Assert-FileIdentity (Join-Path $destination $msi.SelectedMsiPath) $check.payload
      }
      default { throw "Unknown installer oracle operation: $($check.operation)" }
    }
  }
}
