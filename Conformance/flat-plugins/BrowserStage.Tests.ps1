#Requires -Version 7.4

Describe 'Flat browser plugins' -Tag Unit {
  BeforeAll {
    $Root = (Resolve-Path "$PSScriptRoot/../..").Path
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $RuntimeModule = Join-Path $Root 'Core/Libraries/PluginRuntime.psm1'
  }

  It 'loads Playwright from its checkout owner without importing WebDriver' {
    $CommonModule = Join-Path $Root 'Modules/Dumplings.Plugins/Plugins/Browser.Common/Libraries/Browser/BrowserCommon.psm1'
    $Module = Join-Path $Root 'Modules/Dumplings.Plugins/Plugins/Browser.Playwright/Libraries/Browser/Playwright.psm1'
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($CommonModule, $Module)
      $ErrorActionPreference = 'Stop'
      Import-Module -Name $CommonModule
      Import-Module -Name $Module
      if (-not ([Management.Automation.PSTypeName]'Dumplings.WebDriver.WebDriverLeasePool').Type) {
        throw 'Playwright did not load the shared browser broker.'
      }
      if ((Get-Module -All -Name WebDriver, PackageModule) -or ([Management.Automation.PSTypeName]'OpenQA.Selenium.WebDriver').Type) {
        throw 'Playwright loaded an unrelated module or Selenium.'
      }
      'Checkout browser broker verified'
    } -args $CommonModule, $Module
    $LASTEXITCODE | Should -Be 0
    $Output | Should -Contain 'Checkout browser broker verified'
  }

  It 'imports <Selection> in a clean process and exercises its public API without a browser' -ForEach @(
    @{ Selection = 'Browser.Playwright' }
    @{ Selection = 'Browser.WebDriver' }
    @{ Selection = 'Browser.Playwright,Browser.WebDriver' }
  ) {
    $Stage = & $Build -Destination (Join-Path $TestDrive $Selection) -Plugin $Selection.Split(',')
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($StageRoot, $Selection, $RuntimeModule)
      $ErrorActionPreference = 'Stop'
      Set-Location ([IO.Path]::GetTempPath())
      $Plugins = $Selection.Split(',')
      $PlaywrightSelected = 'Browser.Playwright' -in $Plugins
      $WebDriverSelected = 'Browser.WebDriver' -in $Plugins
      $Expected = @('Browser.Common') + $Plugins
      $Installed = (Get-ChildItem -LiteralPath "$StageRoot/Plugins" -Directory).Name
      if (Compare-Object @($Installed | Sort-Object) @($Expected | Sort-Object)) { throw 'Unexpected browser installation contents.' }
      1..2 | ForEach-Object { & "$StageRoot/Import-Plugins.ps1" -Plugin $Plugins }

      if ([bool](Get-Command Read-PlaywrightPageContent -ErrorAction Ignore) -ne $PlaywrightSelected) { throw 'Wrong Playwright exports.' }
      if ([bool](Get-Command New-EdgeDriver -ErrorAction Ignore) -ne $WebDriverSelected) { throw 'Wrong Selenium exports.' }
      if ([bool]([System.Management.Automation.PSTypeName]'OpenQA.Selenium.WebDriver').Type -ne $WebDriverSelected) { throw 'Wrong Selenium assembly state.' }

      if ($PlaywrightSelected) {
        $Page = [pscustomobject]@{}
        $Page | Add-Member ScriptMethod ContentAsync { [Threading.Tasks.Task]::FromResult([object]'<p>offline</p>') }
        if ((Read-PlaywrightPageContent -Page $Page) -cne '<p>offline</p>') { throw 'Playwright did not return detached HTML.' }
        if (Stop-Playwright) { throw 'Stopping with no Playwright lease unexpectedly returned a value.' }
      }
      if ($WebDriverSelected) {
        $env:EDGEWEBDRIVER = Join-Path $StageRoot 'nonexistent-msedgedriver.exe'
        try {
          $null = New-EdgeDriver -Headless
          throw 'Started an unexpected WebDriver session.'
        } catch {
          if ($_.Exception.Message -notlike '*WebDriver executable does not exist*') { throw }
        }
        if (Stop-EdgeDriver) { throw 'Stopping with no WebDriver lease unexpectedly returned a value.' }
      }
      $BrokerTypes = [AppDomain]::CurrentDomain.GetAssemblies().Where({ $_.GetType('Dumplings.WebDriver.WebDriverLeasePool', $false) })
      if ($BrokerTypes.Count -ne 1) { throw 'Expected exactly one browser broker type.' }
      Import-Module $RuntimeModule
      $Definitions = @(foreach ($Plugin in $Plugins) {
          $PluginDir = Join-Path $StageRoot "Plugins/$Plugin"
          $Def = & (Join-Path $PluginDir 'Runtime.ps1')
          $Def.Id = $Plugin
          $DefaultsPath = Join-Path $PluginDir 'Defaults.psd1'
          if (Test-Path -LiteralPath $DefaultsPath -PathType Leaf) {
            $Def.Config = Import-PowerShellDataFile -LiteralPath $DefaultsPath
          }
          $Def
        })
      $PluginRuntime = Start-DumplingsPluginRuntime -Plugin $Definitions
      try {
        $Context = @{
          Storage = [hashtable]::Synchronized(@{}); Items = [ordered]@{}
          TaskName = 'standalone'; WorkerName = 'worker'; InvocationId = '1'
          Task = @{ InvocationSucceeded = $true; InvocationSkipped = $false }
        }
        $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:before' -Context $Context
        if ($Context.Items.Count -ne $Plugins.Count) { throw 'Browser plugins did not assign the expected lease owners.' }
        $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:after' -Context $Context -Reverse
        if ($Context.Items.Count -or $Context.Storage.Count) { throw 'Browser plugins left a lease owner or created an unused pool.' }
      } finally {
        $PluginRuntime.Dispose()
      }
      if (Get-Module -All -Name PackageModule, InstallerParsers, PlaywrightRuntime) { throw 'An unrelated module was loaded.' }
      if (([System.Management.Automation.PSTypeName]'Microsoft.Playwright.IPage').Type) { throw 'The optional Playwright runtime loaded.' }
      'Standalone browser APIs verified'
    } -args $Stage.FullName, $Selection, $RuntimeModule
    $LASTEXITCODE | Should -Be 0
    $Output | Should -Contain 'Standalone browser APIs verified'
  }

  It 'discovers one set of hooks per browser and keeps closed pools only until runner shutdown' {
    $Stage = & $Build -Destination (Join-Path $TestDrive 'browser hooks') -Plugin Browser.Playwright, Browser.WebDriver
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($StageRoot, $RuntimeModule)
      $ErrorActionPreference = 'Stop'
      & "$StageRoot/Import-Plugins.ps1"
      Import-Module $RuntimeModule
      $Definitions = @(foreach ($Plugin in @('Browser.WebDriver', 'Browser.Playwright')) {
          $PluginDir = Join-Path $StageRoot "Plugins/$Plugin"
          $Def = & (Join-Path $PluginDir 'Runtime.ps1')
          $Def.Id = $Plugin
          $Def.Config = Import-PowerShellDataFile -LiteralPath (Join-Path $PluginDir 'Defaults.psd1')
          $Def
        })
      $PluginRuntime = Start-DumplingsPluginRuntime -Plugin $Definitions
      foreach ($Phase in 'task:before', 'task:after', 'worker:before-forced-stop', 'runner:stopping') {
        if ($PluginRuntime.Realm.GetSyncHookSteps($Phase).Length -ne 2) { throw "Wrong hook count for $Phase." }
      }
      $Global:DumplingsStorage = [hashtable]::Synchronized(@{})
      $Context = @{
        Storage = $Global:DumplingsStorage; Items = [ordered]@{}; WorkerName = 'worker'
        TaskName = 'offline'; InvocationId = '1'; Task = @{ InvocationSucceeded = $true; InvocationSkipped = $false }
      }
      $Duration = [timespan]::FromSeconds(10)
      try {
        $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:before' -Context $Context
        foreach ($Browser in 'WebDriver', 'Playwright') {
          $Owner = Get-Variable -Name "Dumplings${Browser}LeaseOwnerId" -Scope Global -ValueOnly
          if ($Owner -cne 'worker/offline/1') { throw "Wrong owner for $Browser." }
          $Pool = $Context.Storage["__Dumplings${Browser}LeasePool"] = [Dumplings.WebDriver.WebDriverLeasePool]::new()
          $Factory = { [Dumplings.WebDriver.WebDriverResource]::new('fake browser', $null, 0, 'offline', @()) }
          $null = $Pool.Acquire($Owner, 'offline', $Factory, $Duration, $Duration)
        }

        $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'worker:before-forced-stop' -Context $Context -Reverse
        foreach ($Browser in 'WebDriver', 'Playwright') {
          $Pool = $Context.Storage["__Dumplings${Browser}LeasePool"]
          if ($null -eq $Pool -or $Pool.GetOutcome('worker/offline/1').Outcome -ne 'Disposed') { throw "Wrong forced shutdown for $Browser." }
        }
        try {
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'task:after' -Context $Context -Reverse
          throw 'A disposed lease did not fail the successful task.'
        } catch [AggregateException] {
          if ($_.Exception.InnerExceptions.Count -ne 2) { throw }
        }
        if ($Context.Task.InvocationSucceeded -or $Context.Items.Count) { throw 'AfterTask did not fail and clear the task lease.' }
        if (Get-Variable -Name DumplingsWebDriverLeaseOwnerId, DumplingsPlaywrightLeaseOwnerId -Scope Global -ErrorAction Ignore) {
          throw 'AfterTask left owner globals behind.'
        }
        1..2 | ForEach-Object { $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'runner:stopping' -Context $Context -Reverse }
        if ($Context.Storage.Count) { throw 'Runner shutdown left a pool registered.' }
      } finally {
        $PluginRuntime.Dispose()
      }
      'Browser hooks verified'
    } -args $Stage.FullName, $RuntimeModule
    $LASTEXITCODE | Should -Be 0
    $Output | Should -Contain 'Browser hooks verified'
  }
}
