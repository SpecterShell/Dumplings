# SPDX-License-Identifier: MIT

function Assert-FeedSourceReplayParity {
  param (
    [string]$Repo,
    [string]$Id,
    [string]$StagedStartup,
    [hashtable]$Source,
    [scriptblock]$NewHandler
  )

  Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
  $Owner = Join-Path $Repo "Modules/Dumplings.Plugins/Plugins/$Id"
  $CheckoutStartup = Join-Path $Owner 'Runtime.ps1'
  Test-Path -LiteralPath $CheckoutStartup -PathType Leaf | Should -BeTrue
  $Results = foreach ($RuntimePath in $CheckoutStartup, $StagedStartup) {
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $Scope = [Dumplings.Core.ResourceScope]::new('feed source parity')
    $Client = [Net.Http.HttpClient]::new((& $NewHandler))
    $HookOwner = Split-Path -Parent $RuntimePath
    $Manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $HookOwner 'Plugin.psd1')
    foreach ($Mod in @($Manifest.Modules)) {
      $ModName = [IO.Path]::GetFileNameWithoutExtension($Mod)
      Remove-Module -Name $ModName -Force -ErrorAction Ignore
      Import-Module -Name (Join-Path $HookOwner $Mod) -Global -ErrorAction Stop
    }
    $Def = & $RuntimePath
    $Def.Id = $Id
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    try {
      $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Registry; Scope = $Scope; HttpClient = $Client }
      $Registry.Seal()
      $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Offline.Feed' -Source $Source
      $Spec = Import-PowerShellDataFile -LiteralPath (Join-Path $Owner 'Assets/Data/Source.psd1')
      $Binding.ScriptPath | Should -BeExactly (Join-Path $HookOwner $Spec.Reader)
      $Binding.Services['http'] | Should -Be $Client
      $Value = @(Invoke-DumplingsTaskSource -Binding $Binding -Scope $Scope)
      $Value.Count | Should -BeGreaterThan 0
      ConvertTo-Json -InputObject $Value -Depth 30 -Compress -WarningAction Stop
    } finally {
      $PluginRuntime.Dispose()
      try { $Scope.Dispose() } finally { $Registry.Dispose(); $Client.Dispose() }
    }
  }
  $Results[1] | Should -BeExactly $Results[0]
}
