#Requires -Version 7.6
# SPDX-License-Identifier: MIT

param([string]$BaselineStage)

Describe 'Plugin-owned browser, messaging and Tauri stages' -Tag Offline {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Package = Join-Path $Root 'Modules/Dumplings.Plugins'
    $Ids = @('Browser.Playwright', 'Browser.WebDriver', 'Host.StatusReport', 'Messaging.Core', 'Messaging.Matrix', 'Messaging.Telegram', 'Provider.Tauri')
    $Stage = & "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin $Ids -Destination "$TestDrive/original services"
    $Relocated = Join-Path $TestDrive 'relocated services'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    Import-Module "$Relocated/PluginLayout.psm1"
    $Layout = Read-DumplingsPluginStore -Path $Relocated

    function Invoke-OfflineLifecycle ([string]$StagePath, [string]$Name) {
      $ReportPath = [IO.Directory]::CreateDirectory((Join-Path $TestDrive $Name)).FullName
      $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -WorkingDirectory $ReportPath -Command {
        param($StagePath, $Root, $Package, $ReportPath)
        $ErrorActionPreference = 'Stop'
        $WarningPreference = 'Stop'
        $HookOwners = @('Host.StatusReport', 'Messaging.Core', 'Browser.Playwright', 'Browser.WebDriver')
        Import-Module "$Root/Core/Libraries/PluginRuntime.psm1"
        if ($StagePath) {
          $null = & "$StagePath/Import-Plugins.ps1" -Plugin $HookOwners
          if (Get-Module PackageModule, InstallerBridge, PlaywrightRuntime -All) { throw 'Unrelated modules loaded.' }
          $StoreRoot = "$StagePath/Plugins"
          $Definitions = @(foreach ($Owner in $HookOwners) {
              $OwnerDir = Join-Path $StoreRoot $Owner
              $Def = & (Join-Path $OwnerDir 'Runtime.ps1')
              $Def.Id = $Owner
              $DefaultsPath = Join-Path $OwnerDir 'Defaults.psd1'
              if (Test-Path -LiteralPath $DefaultsPath -PathType Leaf) {
                $Def.Config = Import-PowerShellDataFile -LiteralPath $DefaultsPath
              }
              $Def
            })
          $PluginRuntime = Start-DumplingsPluginRuntime -Plugin $Definitions
        } else {
          $ImportResult = . "$Root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin $HookOwners -PassThru
          $PluginRuntime = $ImportResult.Runtime
        }
        foreach ($Pair in @(
            @{ Name = 'runner:starting'; Count = 2 }
            @{ Name = 'task:completed'; Count = 1 }
            @{ Name = 'task:before'; Count = 2 }
            @{ Name = 'task:after'; Count = 2 }
            @{ Name = 'worker:before-forced-stop'; Count = 3 }
            @{ Name = 'runner:stopping'; Count = 4 }
          )) {
          if ($PluginRuntime.Realm.GetSyncHookSteps($Pair.Name).Length -ne $Pair.Count) { throw "Wrong hook count for $($Pair.Name)." }
        }
        $Global:DumplingsStorage = [hashtable]::Synchronized(@{})
        $Context = @{
          Storage = $Global:DumplingsStorage; Items = [ordered]@{}
          TaskName = 'Offline.Task'; WorkerName = 'worker'; InvocationId = '2'; InvocationError = $null
          Task = [pscustomobject]@{
            Config = @{ WinGetIdentifier = 'Offline.Package' }; CurrentState = @{ Version = '7.8.9'; Installer = @(); Locale = @() }
            Logs = @(); InvocationSucceeded = $true; InvocationSkipped = $false
          }
          TaskStates = @{ 'Offline.Task' = 'Succeeded' }; OutputPath = $ReportPath; StopReason = 'Completed'
        }
        try {
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'runner:starting' -Context $Context
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:before' -Context $Context
          $LeaseOwners = @(foreach ($Browser in 'Playwright', 'WebDriver') {
              Get-Variable -Name "Dumplings${Browser}LeaseOwnerId" -Scope Global -ValueOnly -ErrorAction Stop
            })
          $Page = [pscustomobject]@{}
          $Page | Add-Member ScriptMethod ContentAsync { [Threading.Tasks.Task]::FromResult([object]'<p>offline</p>') }
          $Html = Read-PlaywrightPageContent -Page $Page
          $Message = ConvertTo-PackageTaskMessage -Task $Context.Task
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:after' -Context $Context -Reverse
          if ($Context.Items.Count) { throw 'A browser lease owner survived AfterTask.' }
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:completed' -Context $Context -Reverse
        } finally {
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'runner:stopping' -Context $Context -Reverse
          $PluginRuntime.Dispose()
        }
        if ($Context.Storage.Contains('__DumplingsMessageQueueRuntime')) { throw 'A queue runtime survived RunnerStopping.' }
        $Status = Get-Content -LiteralPath "$ReportPath/Status/status.json" -Raw | ConvertFrom-Json
        [ordered]@{
          Html = $Html; LeaseOwners = $LeaseOwners; Message = $Message
          Task = $Status.tasks[0].name; Identifier = $Status.tasks[0].identifier; Version = $Status.tasks[0].version
          Succeeded = $Status.summary.succeeded; Dashboard = Test-Path -LiteralPath "$ReportPath/Status/index.html" -PathType Leaf
        } | ConvertTo-Json -Compress
      } -args $StagePath, $Root, $Package, $ReportPath 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output -join "`n"
    }
  }

  It 'keeps shared files and command dependencies with their owners' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Package -Stage $Relocated -Plugin $Ids
    $Layout.Plugins['Messaging.Core'].Requires | Should -Be @('Content.Text', 'Network.Http')
    $Layout.Plugins['Messaging.Matrix'].Requires | Should -Be @('Content.Html', 'Messaging.Core', 'Network.Http', 'Network.Web')
    $Layout.Plugins['Messaging.Telegram'].Requires | Should -Be @('Messaging.Core', 'Network.Http', 'Network.Web')
    $Layout.Plugins['Browser.Playwright'].Requires | Should -BeExactly 'Browser.Common'
    $Layout.Plugins['Browser.WebDriver'].Requires | Should -Be @('Browser.Common', 'Installer.Toolkit')
    $Layout.Plugins['Provider.Tauri'].Requires | Should -BeExactly 'Installer.Toolkit'
    Test-Path -LiteralPath "$Relocated/Plugins/Messaging.Core/Libraries/Messaging/MessageQueue.psm1" | Should -BeTrue
    Test-Path -LiteralPath "$Relocated/Plugins/Browser.Playwright/Hooks/Browser.Common.ps1" | Should -BeFalse
  }

  It 'matches checkout and the supplied baseline for offline browser leases and messaging status' {
    $Actual = Invoke-OfflineLifecycle $Relocated 'relocated report'
    $Actual | Should -BeExactly (Invoke-OfflineLifecycle '' 'checkout report')
    if ($BaselineStage) { $Actual | Should -BeExactly (Invoke-OfflineLifecycle $BaselineStage 'baseline report') }
    $Result = $Actual | ConvertFrom-Json
    $Result.Html | Should -BeExactly '<p>offline</p>'
    $Result.LeaseOwners | Should -Be @('worker/Offline.Task/2', 'worker/Offline.Task/2')
    $Result.Identifier | Should -BeExactly 'Offline.Package'
    $Result.Version | Should -BeExactly '7.8.9'
    $Result.Succeeded | Should -Be 1
    $Result.Dashboard | Should -BeTrue
  }
}
