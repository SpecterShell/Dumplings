#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Plugin descriptor checkout and standalone parity' -Tag Unit, Offline {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Owners = Join-Path $Root 'Modules/Dumplings.Plugins/Plugins'
    $Ids = @('Data.Conversion', 'Network.GitHub', 'Credentials.Token')
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Built = & $Build -Plugin $Ids -Destination (Join-Path $TestDrive 'assembled store')
    $Relocated = Join-Path $TestDrive 'relocated store'
    Move-Item -LiteralPath $Built.FullName -Destination $Relocated

    function Invoke-PilotCommands([string]$Store, [bool]$Standalone) {
      $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
        param($Store, $Standalone)
        $ErrorActionPreference = 'Stop'
        $WarningPreference = 'SilentlyContinue'
        Set-Location ([IO.Path]::GetTempPath())
        if ($Standalone) {
          $null = . (Join-Path $Store 'Import-Plugins.ps1')
          $OwnerRoot = Join-Path $Store 'Plugins'
        } else {
          $OwnerRoot = $Store
          foreach ($Id in 'Data.Conversion', 'Network.GitHub', 'Credentials.Token') {
            Import-Module (Join-Path $OwnerRoot "$Id/$Id.psm1") -Global -ErrorAction Stop
          }
        }
        if (Get-Module PluginRuntime, Framework, PackageModule, InstallerParsers -All) { throw 'Command import loaded unrelated runtime code.' }
        foreach ($Name in 'Copy-Object', 'Invoke-GitHubApi', 'New-DumplingsTokenCredential') {
          if (@(Get-Command $Name -All -ListImported).Count -ne 1) { throw "Duplicate command owner for '$Name'." }
        }
        $Copy = Copy-Object @{ Value = @('unchanged'); Empty = @() }
        $Credential = New-DumplingsTokenCredential -Token $null
        try { $Anonymous = $null -eq $Credential.GetToken() } finally { $Credential.Dispose() }
        $Api = Get-Command Invoke-GitHubApi
        if ($Api.ModuleName -cne 'Network.GitHub' -or !$Api.Parameters.ContainsKey('Uri')) { throw 'Proxy metadata was lost.' }
        if (Get-Command Initialize-GitHubApiRequest -ErrorAction Ignore) { throw 'A private GitHub helper escaped.' }
        if ((Get-Help Invoke-GitHubApi -Full).Name -ne 'Invoke-RestMethod') { throw 'Proxy help forwarding was lost.' }
        $Prefix = 'Invoke-GitHubAp'
        if ((TabExpansion2 -InputScript $Prefix -CursorColumn $Prefix.Length).CompletionMatches.CompletionText -notcontains 'Invoke-GitHubApi') {
          throw 'Command completion was lost.'
        }
        [ordered]@{
          Timestamp  = (ConvertFrom-UnixTimeSeconds 0).ToString('O')
          Copy       = $Copy.Value[0]
          EmptyCount = $Copy.Empty.Count
          Anonymous  = $Anonymous
          Modules    = @((Get-Command Copy-Object).ModuleName, $Api.ModuleName, (Get-Command New-DumplingsTokenCredential).ModuleName)
        } | ConvertTo-Json -Compress
      } -args $Store, $Standalone 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output -join "`n"
    }
  }

  It 'copies the same owner tree with no generated dependency or export metadata' {
    (Get-ChildItem -LiteralPath (Join-Path $Relocated 'Plugins') -Directory).Name | Sort-Object | Should -Be @('Credentials.Token', 'Data.Conversion', 'Network.GitHub', 'Network.Http')
    Test-Path -LiteralPath (Join-Path $Relocated 'Plugins.psd1') | Should -BeFalse
    foreach ($Id in $Ids) {
      $Source = Join-Path $Owners $Id
      $Target = Join-Path $Relocated "Plugins/$Id"
      foreach ($File in Get-ChildItem -LiteralPath $Source -File -Recurse) {
        $Relative = [IO.Path]::GetRelativePath($Source, $File.FullName).Replace('\', '/')
        if ($Relative -cmatch '\A(?:Tests|Tools)/') { continue }
        (Get-FileHash -LiteralPath (Join-Path $Target $Relative)).Hash | Should -BeExactly (Get-FileHash -LiteralPath $File.FullName).Hash
      }
      Test-Path -LiteralPath (Join-Path $Target 'Tests') | Should -BeFalse
      Test-Path -LiteralPath (Join-Path $Target 'Initialize.ps1') | Should -BeFalse
    }
  }

  It 'keeps standalone command behavior, help, completion and ownership identical to checkout' {
    $Actual = Invoke-PilotCommands $Relocated $true
    $Expected = Invoke-PilotCommands $Owners $false
    $Actual | Should -BeExactly $Expected
    ($Actual | ConvertFrom-Json).Anonymous | Should -BeTrue
  }

  It 'loads a configured credential instance from the relocated store and disposes it' {
    $Preset = Join-Path $TestDrive 'Preset.yaml'
    $Relative = [IO.Path]::GetRelativePath($TestDrive, $Relocated).Replace("'", "''")
    Set-Content -LiteralPath $Preset @"
- { id: pilot, name: 'core:plugin-store', config: { path: '$Relative' } }
- { name: Data.Conversion }
- { name: Network.GitHub }
- { id: anonymous, name: Credentials.Token }
"@
    $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
      param($Core, $Preset)
      $ErrorActionPreference = 'Stop'
      Import-Module powershell-yaml
      Import-Module (Join-Path $Core 'Libraries/PluginStore.psm1')
      $Plan = Get-DumplingsPluginLoadPlan -Path $Preset
      $Loaded = . Import-DumplingsPluginLoadPlan -Plan $Plan -PassThru
      try {
        if ($Loaded.InstallerPresetEnabled) { throw 'Credential selection activated an installer backend.' }
        $Credential = $Loaded.Runtime.Registry.Resolve('credential.token', 'anonymous')
        if ($null -ne $Credential.GetToken()) { throw 'Default anonymous credentials changed.' }
      } finally { $Loaded.Runtime.Dispose() }
      try { $null = $Credential.GetToken(); throw 'Credential was not disposed.' }
      catch { if ($_.Exception.Message -notmatch 'disposed') { throw } }
      'Relocated runtime passed'
    } -args (Join-Path $Root 'Core'), $Preset 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'Relocated runtime passed'
  }

  It 'injects command maps from the exported store into the bundled runtime' {
    $Stage = & $Build -Plugin $Ids -IncludeCore -Destination (Join-Path $TestDrive 'runtime store')
    Import-Module (Join-Path $Root 'Core/Libraries/PluginLayout.psm1') -ErrorAction Stop
    $Layout = Read-DumplingsPluginStore -Path $Stage.FullName
    foreach ($Id in $Ids) {
      $Layout.Plugins[$Id].Metadata.Id | Should -BeExactly $Id
      $ExpectedRequires = if ($Id -eq 'Network.GitHub') { @('Network.Http') } else { @() }
      $Layout.Plugins[$Id].Requires | Should -Be $ExpectedRequires
      $Layout.Plugins[$Id].Modules | Should -Be @("$Id.psm1")
    }
    $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
      param($Stage)
      $ErrorActionPreference = 'Stop'
      Import-Module (Join-Path $Stage 'PluginLayout.psm1') -ErrorAction Stop
      $null = & (Join-Path $Stage 'Import-Plugins.ps1') -Runtime
      $Definitions = @(foreach ($Id in 'Data.Conversion', 'Network.GitHub', 'Credentials.Token') {
          New-DumplingsPluginServiceDefinition -Path $Stage -Plugin $Id
        })
      $Runtime = Start-DumplingsPluginRuntime -Plugin $Definitions -Confirm:$false
      try {
        $Data = $Runtime.Registry.Resolve('Data.Conversion', 'Data.Conversion')
        $GitHub = $Runtime.Registry.Resolve('Network.GitHub', 'Network.GitHub')
        if ($Data.Count -ne 6 -or $GitHub.Count -ne 1 -or !$GitHub.ContainsKey('Invoke-GitHubApi')) { throw 'The injected command surface changed.' }
        if ((& $Data['ConvertFrom-UnixTimeSeconds'] 0) -ne [datetime]::UnixEpoch) { throw 'The injected command does not run.' }
      } finally { $Runtime.Dispose() }
      'Injected command maps passed'
    } -args $Stage.FullName 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'Injected command maps passed'
  }

  It 'rejects an unknown owner without creating a partial store' {
    $Destination = Join-Path $TestDrive 'not assembled'
    { & $Build -Plugin Source.NotInstalled -Destination $Destination } | Should -Throw "*Unknown plugin 'Source.NotInstalled'*"
    Test-Path -LiteralPath $Destination | Should -BeFalse
  }
}
