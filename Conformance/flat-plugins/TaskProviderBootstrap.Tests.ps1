#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Native task bootstrap registration' -Skip:(-not $IsWindows) {
  It 'registers and invokes a <Kind> context using <Loader>' -ForEach @(
    @{ Loader = 'the simple stage'; Plugin = 'Task.Simple'; Kind = 'SimpleTask' }
    @{ Loader = 'the package stage'; Plugin = 'Task.Package'; Kind = 'PackageTask' }
    @{ Loader = 'the checkout preset'; Plugin = $null; Kind = 'SimpleTask' }
    @{ Loader = 'the checkout preset'; Plugin = $null; Kind = 'PackageTask' }
  ) {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    $provider = 'Task.' + ($Kind -replace 'Task$')
    $providerPath = Join-Path $repo "Modules/Dumplings.Plugins/Plugins/$provider/$provider.psm1"
    $taskDirectory = (New-Item -ItemType Directory -Path (Join-Path $TestDrive "$Kind provider using $Loader")).FullName
    [IO.File]::WriteAllText((Join-Path $taskDirectory 'Script.ps1'), 'param($Context) $Context.Config.Observed = $Context.Type')
    $store = if ($Plugin) {
      $stage = & (Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $TestDrive "stage $Plugin") -Plugin $Plugin
      $other = if ($Plugin -eq 'Task.Simple') { 'Task.Package' } else { 'Task.Simple' }
      Test-Path -LiteralPath (Join-Path $stage.FullName "Plugins/$other") | Should -BeFalse
      $providerPath = Join-Path $stage.FullName "Plugins/$provider/$provider.psm1"
      $stage.FullName
    } else {
      Join-Path $repo 'Modules/Dumplings.Plugins'
    }
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
      param($Helper, $Core, $Store, $TaskDirectory, $Kind, $Provider, $ProviderPath)
      $ErrorActionPreference = 'Stop'
      Import-Module (Join-Path $Core 'TaskProviders.psm1') -Scope Local
      Import-Module (Join-Path $Core 'Framework.psm1') -Scope Local
      Import-Module (Join-Path $Core 'Logging.psm1') -Global
      Initialize-DumplingsTaskProviders
      $scope = [Dumplings.Core.ResourceScope]::new('task provider proof')
      $ownedPath = $null
      try {
        . $Helper -StorePath $Store -Plugin $Provider
        if ((Get-Command "New-Dumplings${Kind}Context").Module.Path -ne $ProviderPath) {
          throw 'The context factory did not load from its provider module.'
        }
        $properties = @{ Name = 'Fixture'; Path = $TaskDirectory; Config = @{} }
        $Other = $Kind -eq 'SimpleTask' ? 'PackageTask' : 'SimpleTask'
        try {
          $null = New-DumplingsProviderTask -Name $Other -Properties $properties -Scope $scope
          throw "The preset registered the unselected provider '$Other'."
        } catch {
          if ($_.Exception.Message -notlike "No task provider registered for '$Other'*") { throw }
        }
        $context = New-DumplingsProviderTask -Name $Kind -Properties $properties -Scope $scope
        if ($context.PSObject.Methods['Invoke'] -or ([Management.Automation.PSTypeName]'SimpleTask').Type -or
          ([Management.Automation.PSTypeName]'PackageTask').Type) { throw 'A legacy model was loaded.' }
        if ($Kind -eq 'PackageTask') {
          $ownedPath = Join-Path $TaskDirectory 'owned [fixture].bin'
          [IO.File]::WriteAllText($ownedPath, 'owned')
          $context.InstallerFiles['https://example.invalid/payload.bin'] = $ownedPath
        }
        $null = Invoke-DumplingsProviderTask -Task $context -Preference @{}
        if (-not $context.InvocationSucceeded -or $context.InvocationSkipped -or $context.Config.Observed -cne $Kind) {
          throw 'The task did not run with its native context.'
        }
      } finally {
        $scope.Dispose()
        Clear-DumplingsTaskProviders
      }
      if ($ownedPath -and (Test-Path -LiteralPath $ownedPath)) { throw 'The task scope did not delete its owned artifact.' }
      'native context invoked'
    } -args "$repo/Utilities/Testing/Import-DumplingsTestPlugins.ps1", (Join-Path $repo 'Core/Libraries'), $store, $taskDirectory, $Kind, $provider, $providerPath 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
    $output | Should -Contain 'native context invoked'
  }
}
