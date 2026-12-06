#Requires -Version 7.4

Describe 'Unified store service composition' {
  BeforeAll {
    $root = (Get-Item (Join-Path $PSScriptRoot '../..')).FullName
    $build = Join-Path $root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
  }

  It 'exports every checkout owner and its runtime files together' {
    Import-Module "$root/Core/Libraries/PluginLayout.psm1" -ErrorAction Stop
    $checkout = Join-Path $root 'Modules/Dumplings.Plugins'
    $ids = (Read-DumplingsPluginStore -Path $checkout).Order
    $stage = & $build -Destination (Join-Path $TestDrive 'complete store') -Plugin $ids
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $checkout -Stage $stage.FullName -Plugin $ids
    Test-Path -LiteralPath "$stage/Core" | Should -BeFalse
  }

  It 'injects a command from the selected installation and excludes ambient functions' -Skip:(-not $IsWindows) {
    $stage = (& $build -Destination "$TestDrive/stage" -Plugin Installer.Toolkit -IncludeCore).FullName
    $text = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($stage)
      $ErrorActionPreference = 'Stop'
      Import-Module "$stage/PluginLayout.psm1"
      function Get-PEArchitectureInfo { throw 'ambient function invoked' }
      try { $null = New-DumplingsPluginServiceDefinition "$stage" 'Installer.Toolkit'; throw 'accepted ambient export' }
      catch { if ($_.Exception.Message -notlike '*has no imported injectable commands*') { throw } }
      $null = & "$stage/Import-Plugins.ps1" -Runtime
      $provider = New-DumplingsPluginServiceDefinition "$stage" 'Installer.Toolkit'
      $consumer = @{ Id = 'Consumer'; Requires = @{ 'Installer.Toolkit' = 'Installer.Toolkit' }; Provides = @('machine'); Apply = {
          param($context)
          $read = $context.Services['Installer.Toolkit']['Get-PEArchitectureInfo']
          if ($read.Module.Path -cne (Join-Path $stage 'Plugins/Installer.Toolkit/Libraries/Infrastructure/PEArchitecture.psm1')) {
            throw 'The architecture command came from the ambient shell instead of Toolkit.'
          }
          $context.Provide('machine', (& $read -Path "$PSHOME/pwsh.exe").NativeArchitecture)
        } 
      }
      $runtime = Start-DumplingsPluginRuntime -Plugin $consumer, $provider
      try { $runtime.Registry.Resolve('machine', 'Consumer') } finally { $runtime.Dispose() }
    } -args $stage
    $LASTEXITCODE | Should -Be 0
    $text | Should -BeIn @('x86', 'x64', 'arm64')
  }

  It 'creates a package task context and makes a detached update decision without the PackageModule bootstrap' -Skip:(-not $IsWindows) {
    $stage = (& $build -Destination "$TestDrive/package stage" -Plugin Task.Package).FullName
    $taskPath = (New-Item -ItemType Directory -Path "$TestDrive/example task").FullName
    Set-Content "$taskPath/Script.ps1" 'throw "Discovery must not run in this test."'
    $text = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($stage, $taskPath)
      $ErrorActionPreference = 'Stop'
      $global:DumplingsPreference = @{}
      $null = . "$stage/Import-Plugins.ps1"
      $task = New-DumplingsPackageTaskContext -Properties @{ Name = 'Test.Package'; Path = $taskPath; Config = @{} }
      try {
        $candidate = @{ Version = '2'; Installer = @(@{ InstallerUrl = 'https://example.invalid/package.exe' }); Locale = @() }
        $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $null
        if ($decision.StatusFlags -notcontains 'New' -or $task.CurrentState.Version -or (Get-Module PackageModule) -or
          ([Management.Automation.PSTypeName]'PackageTask').Type -or $task.PSObject.Methods['Invoke']) {
          throw 'Unexpected task decision or bootstrap.'
        }
        'detached'
      } finally { $task.ArtifactOwner.Dispose() }
    } -args $stage, $taskPath
    $LASTEXITCODE | Should -Be 0
    $text | Should -Contain 'detached'
  }

  It 'runs a tracked decision and writes state using only staged task owners and a borrowed fixture' -Skip:(-not $IsWindows) {
    $stage = (& $build -Destination "$TestDrive/tracked task stage" -Plugin Task.Package).FullName
    $taskPath = (New-Item -ItemType Directory -Path "$TestDrive/tracked fixture").FullName
    [IO.File]::WriteAllText((Join-Path $taskPath 'Script.ps1'), 'throw "Discovery must not run in this test."')
    $logging = Join-Path $root 'Core/Libraries/Logging.psm1'
    $text = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($Stage, $TaskPath, $Logging)
      $ErrorActionPreference = 'Stop'
      Import-Module $Logging -Global
      $null = & "$Stage/Import-Plugins.ps1"
      $Global:DumplingsPreference = @{ EnableWrite = $true; EnableMessage = $false; EnableSubmit = $false }
      $Global:DumplingsCache = $TaskPath
      $Commands = @{
        'Get-DumplingsTaskUpdate'                      = 'Task.Commands/Libraries/Tasks/TaskUpdate.psm1'
        'Write-DumplingsTaskState'                     = 'Task.Commands/Libraries/Tasks/TaskEffects.psm1'
        'Get-PackageTaskInstallerUpdate'               = 'Network.InstallerTracking/Libraries/Networking/InstallerTracking.psm1'
        'Register-PackageTaskCachedInstallerSignature' = 'Network.InstallerTracking/Libraries/Infrastructure/InstallerSignature.psm1'
        'Get-InstallerSourceIdentity'                  = 'Network.SourceIdentity/Libraries/Networking/SourceIdentity.psm1'
      }
      foreach ($Name in $Commands.Keys) {
        if ((Get-Command $Name).Module.Path -ne (Join-Path $Stage "Plugins/$($Commands[$Name])")) {
          throw "$Name did not load from its staged owner."
        }
      }

      $Borrowed = Join-Path $TaskPath 'borrowed [fixture].bin'
      [IO.File]::WriteAllText($Borrowed, '2.0')
      $Url = 'https://example.invalid/payload.bin'
      $Task = New-DumplingsPackageTaskContext -Properties @{ Name = 'Test.Tracked'; Path = $TaskPath; Config = @{} }
      $Task.CurrentState.Installer = @(@{ InstallerUrl = $Url; Architecture = 'x64' })
      try {
        $Decision = Get-DumplingsTaskUpdate -Context $Task -InstallerTracking @{
          Validator   = 'Hash'
          RequestKey  = 'offline-fixture'
          Probe       = { throw 'A hash-only decision must not probe.' }
          Download    = { @{ Path = $Borrowed } }.GetNewClosure()
          ReadVersion = { param($Path) [IO.File]::ReadAllText($Path) }
        }
        if (!$Decision.Accepted -or $Task.CurrentState.Version -or $Task.InstallerFiles.Count) { throw 'Tracking did not produce a detached decision.' }
        Complete-DumplingsTaskUpdate -Context $Task -Update $Decision
        Complete-DumplingsTaskUpdate -Context $Task -Update $Decision
        $Saved = Get-Content -LiteralPath (Join-Path $TaskPath 'State.yaml') -Raw | ConvertFrom-Yaml -Ordered
        $Hash = (Get-FileHash -LiteralPath $Borrowed).Hash
        if ($Saved.Version -ne '2.0' -or $Saved.Installer[0].InstallerSha256 -cne $Hash -or $Task.InstallerFiles[$Url] -ne $Borrowed -or
          @(Get-ChildItem -LiteralPath $TaskPath -Filter 'Log_*.yaml').Count -ne 1) { throw 'Tracking did not adopt and write the accepted bytes exactly once.' }
      } finally { $Task.ArtifactOwner.Dispose() }
      if (!(Test-Path -LiteralPath $Borrowed -PathType Leaf) -or (Get-Module -Name PackageModule)) {
        throw 'The stage deleted a borrowed artifact or loaded the checkout umbrella.'
      }
      'tracked state written and borrowed fixture preserved'
    } -args $stage, $taskPath, $logging 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($text -join "`n")
    $text | Should -Contain 'tracked state written and borrowed fixture preserved'
  }
}
