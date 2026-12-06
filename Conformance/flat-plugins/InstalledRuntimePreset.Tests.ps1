#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Installer runtime from one installed-store preset' -Tag Offline -Skip:(-not $IsWindows) {
  It 'activates the root instances using only installed factories (<Mode>)' -ForEach @(
    @{ Mode = 'root Native MSI'; Managed = $false }
    @{ Mode = 'alternate Managed MSI'; Managed = $true }
  ) {
    $Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Checkout = Join-Path $Repo 'Modules/Dumplings.Plugins'
    $Providers = @(
      'Installer.MSI', 'Installer.MSI.InProcess', 'Installer.AdvancedInstaller', 'Installer.AdvancedInstaller.InProcess', 'Installer.Inno.InProcess',
      'Installer.NSIS.InProcess', 'Installer.QtInstallerFramework.InProcess', 'Installer.SetupFactory.InProcess'
    )
    $Selection = @('Installer.Toolkit') + $Providers
    $Project = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ($Managed ? 'managed' : 'default'))).FullName
    $Stage = (& "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin $Selection -Destination "$Project/stage" -IncludeCore).FullName
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Checkout -Stage $Stage -Plugin $Selection

    Import-Module powershell-yaml -RequiredVersion 0.4.12
    $RootPreset = Get-Content -LiteralPath "$Repo/Preset.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $Selected = @($RootPreset | Where-Object { $_.name -cin $Selection })
    $Selected | ForEach-Object { $_.name } | Sort-Object | Should -Be ($Selection | Sort-Object)
    $Rows = @($RootPreset | Where-Object { $_.name -cin $Selection -or (!$_.name -and $_.id -cin $Selected.id) })
    if ($Managed) {
      $Rows += @{ id = 'msi-parser'; disabled = $true }
      $Rows += @{ id = 'managed-msi'; name = 'Installer.MSI.InProcess'; config = @{ Reader = 'Managed' } }
    }
    $Preset = & "$Repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$Project/Preset.yaml" -Store @{ installed = $Stage } -Row $Rows

    $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $Project -Command {
      param($Preset, $Stage, $Checkout, $Limit, $UseManaged)
      $ErrorActionPreference = 'Stop'
      Import-Module powershell-yaml -RequiredVersion 0.4.12
      Import-Module "$Stage/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
      Add-Type -Path $Limit
      [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
      $Plan = Get-DumplingsPluginLoadPlan -Path $Preset
      $InstalledPrefix = (Join-Path $Stage 'Plugins') + [IO.Path]::DirectorySeparatorChar
      $Managed = $UseManaged -ceq 'True'
      if ($Plan.Entries.Id -cnotcontains 'Installer.MSI.InProcess' -or
        @($Plan.Entries | Where-Object Runtime).Count -ne 7 -or ($Plan.Entries | Where-Object Id -CEQ 'Installer.MSI').Runtime) {
        throw 'The plan did not select the expected runtime factories.'
      }
      foreach ($Entry in $Plan.Entries) {
        if (!$Entry.Directory.StartsWith($InstalledPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw "Not an installed plugin: $($Entry.Id)" }
      }
      $Loaded = . Import-DumplingsPluginLoadPlan -Plan $Plan -PassThru
      try {
        if (!$Loaded.InstallerPresetEnabled -or $Loaded.Runtime.Registry.Resolve('advanced-installer-msi', 'Installer.AdvancedInstaller') -isnot [scriptblock]) {
          throw 'The installed Advanced Installer owner did not provide its MSI service.'
        }
        $Optional = (Get-EnabledInstallerFamilyRegistry).Plugins
        if ((@($Optional.Id | Sort-Object) -join ',') -cne 'advanced-installer,inno,msi,nsis,qt-installer-framework,setup-factory') {
          throw "The installed registry does not match the selected instances: $($Optional.Id -join ', ')."
        }
        $Registry = Get-EnabledInstallerFamilyRegistry
        $Msi = $Loaded.Runtime.Registry.Resolve('installer.family', ($Managed ? 'managed-msi' : 'msi-parser'))
        if (![object]::ReferenceEquals($Registry.ByName['msi'], $Msi)) { throw 'The selected MSI variant did not supply the MSI family.' }
        foreach ($Id in 'advanced-installer', 'inno', 'msi', 'nsis', 'qt-installer-framework', 'setup-factory') {
          $Result = Invoke-InstallerFamilyOperation -Registry $Registry -Family $Id -Operation Inspect -Path (Join-Path $PSHOME 'pwsh.dll')
          if ($Result.Applicability -cne 'mismatch' -or $Result.DiagnosticKind) { throw "Expected a clean mismatch for $Id." }
          "mismatch: $Id"
        }
        $CheckoutPrefix = $Checkout + [IO.Path]::DirectorySeparatorChar
        if (Get-Module -All | Where-Object { $_.Path -and $_.Path.StartsWith($CheckoutPrefix, [StringComparison]::OrdinalIgnoreCase) }) {
          throw 'The installed composition loaded a module from the checkout store.'
        }
      } finally {
        if ($Loaded.InstallerPresetEnabled) { Disable-InstallerParserPreset }
      }
      if ((Get-EnabledInstallerFamilyRegistry).Plugins.Count) { throw 'The installer runtime was not cleared.' }
    } -args $Preset, $Stage, $Checkout, "$PSScriptRoot/Support/ChildProcessLimit.cs", ([string]$Managed) 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    @($Output -like 'mismatch:*') | Should -HaveCount 6

    $Cli = Join-Path $Repo 'Toolkits/installer/Invoke-DumplingsInstaller.ps1'
    $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $Project -File $Cli -StageRoot $Stage -PresetPath $Preset 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    ($Output | ConvertFrom-Json).Families.Id | Should -BeExactly @('advanced-installer', 'inno', 'msi', 'nsis', 'qt-installer-framework', 'setup-factory')
  }
}
