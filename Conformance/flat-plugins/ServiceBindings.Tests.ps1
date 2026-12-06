#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'result', Justification = 'Pester shares BeforeAll variables with It blocks.')]
param()

Describe 'Composed store service bindings' -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module "$repo/Core/Libraries/PluginLayout.psm1" -Scope Local
    $owners = (Read-DumplingsPluginStore -Path "$repo/Modules/Dumplings.Plugins").Order
    $stage = & (Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $TestDrive 'services') -Plugin $owners -IncludeCore
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
      param($StageRoot)
      $ErrorActionPreference = 'Stop'
      $WarningPreference = 'SilentlyContinue'
      Import-Module (Join-Path $StageRoot 'PluginLayout.psm1') -Scope Local
      $layout = Read-DumplingsPluginStore -Path $StageRoot
      $null = & (Join-Path $StageRoot 'Import-Plugins.ps1') -Runtime

      $providers = [Collections.Generic.List[object]]::new()
      $requirements = @{}
      $observed = @{}
      foreach ($id in $layout.Order) {
        $plugin = $layout.Plugins[$id]
        $paths = @(foreach ($entry in $plugin.Modules) {
            $path = Join-Path $plugin.Directory $entry
            if ([IO.Path]::GetExtension($path) -eq '.psd1') {
              $module = Import-PowerShellDataFile -LiteralPath $path
              if ($module.RootModule) { $path = Join-Path (Split-Path -Parent $path) $module.RootModule }
            }
            $path
          })
        $installed = @(Get-Module -All | Where-Object Path -In $paths)
        foreach ($path in $paths) {
          if ($path -notin $installed.Path) { throw "The import omitted '$path' from '$id'." }
        }
        $exports = @($installed | ForEach-Object { $_.ExportedFunctions.Keys } | Sort-Object -Unique)
        if (-not $exports) { continue }
        $observed[$id] = @{ BindingError = $null; Commands = @(); Expected = $exports; Shadowed = @() }
        try {
          $providers.Add((New-DumplingsPluginServiceDefinition -Path $StageRoot -Plugin $id))
          $requirements[$id] = $id
        } catch {
          $observed[$id].BindingError = $_.Exception.Message
        }
        $shadowed = foreach ($name in $exports) {
          $commands = @(Get-Command -Name $name -All -ListImported -ErrorAction Ignore)
          $owner = $commands[0].Module.Path
          $root = Join-Path $StageRoot "Plugins/$id"
          $relative = if ($owner) { [IO.Path]::GetRelativePath($root, $owner) }
          if ($commands.Count -ne 1 -or !$relative -or [IO.Path]::IsPathRooted($relative) -or $relative -match '^\.\.([\\/]|$)') {
            $candidates = @(foreach ($command in $commands) { "$($command.CommandType): $($command.Module.Path)" })
            "${name}: $($candidates -join '; ')"
          }
        }
        $observed[$id].Shadowed = @($shadowed)
      }

      # Bind public commands without invoking runner hooks or activating installed runtime instances.
      $providers.Add(@{
          Id       = 'BindingsProof'
          Requires = $requirements
          Provides = @('conformance.bindings')
          Apply    = { param($context) $context.Provide('conformance.bindings', $context.Services) }
        })
      $runtime = Start-DumplingsPluginRuntime -Plugin $providers.ToArray()
      try {
        $injected = $runtime.Registry.Resolve('conformance.bindings', 'BindingsProof')
        foreach ($id in $requirements.Keys) {
          $service = $injected[$id]
          $observed[$id].SameBinding = [object]::ReferenceEquals($service, $runtime.Registry.Resolve($id, $id))
          $observed[$id].Commands = @(foreach ($name in $service.Keys) {
              $visible = Get-Command -Name $name -ListImported
              @{
                Name = $name; CommandName = $service[$name].Name
                Type = [string]$service[$name].CommandType; VisibleType = [string]$visible.CommandType
                Path = $service[$name].Module.Path
              }
            })
        }
        $split = if ($requirements.ContainsKey('Network.Web')) { $injected['Network.Web']['Split-Uri'] }
        $ini = if ($requirements.ContainsKey('Data.Object')) { $injected['Data.Object']['ConvertFrom-Ini'] }
        @{
          Services             = $observed
          DependencyDuplicates = @(foreach ($id in $layout.Order) {
              $layout.Plugins[$id]['Requires'] | Group-Object | Where-Object Count -GT 1 | ForEach-Object { "$id -> $($_.Name)" }
            })
          StageCount           = $layout.Plugins.Count
          UniqueOrderCount     = @($layout.Order | Sort-Object -Unique).Count
          OfflineUri           = if ($split) { & $split -Uri 'https://example.invalid/path?key=value' }
          OfflineIni           = if ($ini) { & $ini -Content "[section]`nkey=value" }
        } | ConvertTo-Json -Compress -Depth 16
      } finally {
        $runtime.Dispose()
      }
    } -args $stage.FullName 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
    $result = $output | ConvertFrom-Json -AsHashtable
  }

  It 'has a unique dependency order and covers every staged service with exports' {
    $result.DependencyDuplicates | Should -HaveCount 0
    $result.UniqueOrderCount | Should -Be $result.StageCount
    $result.StageCount | Should -Be $owners.Count
    foreach ($Id in 'Data.Object', 'Network.Web', 'Messaging.Core', 'Installer.AdvancedInstaller', 'WinGet.Update') {
      $result.Services.Keys | Should -Contain $Id
    }
  }

  It 'injects every installed public function without shadowing' {
    foreach ($PluginId in $result.Services.Keys) {
      $service = $result.Services[$PluginId]
      $service.Shadowed | Should -HaveCount 0 -Because "$PluginId shadowed: $($service.Shadowed -join '; ')"
      $service.BindingError | Should -BeNullOrEmpty -Because "$PluginId binding: $($service.BindingError)"
      $service.SameBinding | Should -BeTrue -Because "$PluginId must retain the same binding"
      ($service.Commands.Name | Sort-Object) | Should -Be ($service.Expected | Sort-Object)
      $owner = Join-Path $stage.FullName "Plugins/$PluginId"
      foreach ($command in $service.Commands) {
        $command.Type | Should -BeIn @('Function', 'Filter')
        $command.Type | Should -BeExactly $command.VisibleType
        $command.CommandName | Should -BeExactly $command.Name
        $relative = [IO.Path]::GetRelativePath($owner, $command.Path)
        [IO.Path]::IsPathRooted($relative) | Should -BeFalse
        $relative | Should -Not -Match '^\.\.([\\/]|$)'
      }
    }
  }

  It 'can invoke pure command bindings without contacting an external service' {
    $result.OfflineUri | Should -BeExactly 'https://example.invalid/'
    $result.OfflineIni.section.key | Should -BeExactly 'value'
  }
}
