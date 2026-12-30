#Requires -Version 7.6
<#
.SYNOPSIS
  Run a component's offline unit tests or its complete fixture-enabled suite.
.PARAMETER Component
  Component to test. Plugins runs the merged plugin test tree.
.PARAMETER Offline
  Select explicit Unit groups in the plugin suite and prohibit fixture downloads.
  Core's entire suite uses synthetic task roots and can always run offline.
.PARAMETER Container
  Optional Pester test container filename(s) (e.g. PluginRuntime.Tests.ps1) to filter the run.
#>
param (
  [Parameter(Mandatory)]
  [ValidateScript({ $_ -in @('Core', 'Plugins') })]
  [ArgumentCompleter({
      param($CommandName, $ParameterName, $WordToComplete, $CommandAst, $FakeBoundParameters)
      $Needle = ([string]$WordToComplete).Trim("'", '"')
      foreach ($Item in @(
          @{ Name = 'Core'; Tip = 'Core host, Cordis kernel, preset loader, and completion tests' }
          @{ Name = 'Plugins'; Tip = 'Plugin store and per-plugin test suites' }
        )) {
        if ($Needle.Length -eq 0 -or $Item.Name.StartsWith($Needle, [StringComparison]::OrdinalIgnoreCase)) {
          [System.Management.Automation.CompletionResult]::new($Item.Name, $Item.Name, 'ParameterValue', $Item.Tip)
        }
      }
    })]
  [string]$Component,

  [switch]$Offline,

  [ArgumentCompleter({
      param($CommandName, $ParameterName, $WordToComplete, $CommandAst, $FakeBoundParameters)
      $Base = $PWD.ProviderPath
      $Comp = if ($FakeBoundParameters.ContainsKey('Component')) { [string]$FakeBoundParameters['Component'] } else { '' }
      $Roots = [Collections.Generic.List[string]]::new()
      if ($Comp -eq '' -or $Comp -ieq 'Core') {
        $CoreDir = Join-Path $Base 'Core/Tests'
        if ([IO.Directory]::Exists($CoreDir)) { $Roots.Add($CoreDir) }
      }
      if ($Comp -eq '' -or $Comp -ieq 'Plugins') {
        $PluginTests = Join-Path $Base 'Modules/Dumplings.Plugins/Tests'
        if ([IO.Directory]::Exists($PluginTests)) { $Roots.Add($PluginTests) }
        $PluginsRoot = Join-Path $Base 'Modules/Dumplings.Plugins/Plugins'
        if ([IO.Directory]::Exists($PluginsRoot)) {
          foreach ($Sub in [IO.Directory]::EnumerateDirectories($PluginsRoot)) {
            $SubTests = Join-Path $Sub 'Tests'
            if ([IO.Directory]::Exists($SubTests)) { $Roots.Add($SubTests) }
          }
        }
      }
      $Needle = ([string]$WordToComplete).Trim("'", '"')
      $HasWild = [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($Needle)
      $Seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
      $PrefixHits = [Collections.Generic.List[object]]::new(); $SubHits = [Collections.Generic.List[object]]::new()
      foreach ($Dir in $Roots) {
        try {
          foreach ($File in [IO.Directory]::EnumerateFiles($Dir, '*.Tests.ps1', [IO.SearchOption]::AllDirectories)) {
            $Leaf = [IO.Path]::GetFileName($File)
            if (-not $Seen.Add($Leaf)) { continue }
            $Match = if ($Needle.Length -eq 0) { 1 } elseif ($HasWild) { if ($Leaf -like $Needle) { 1 } else { 0 } } elseif ($Leaf.StartsWith($Needle, [StringComparison]::OrdinalIgnoreCase)) { 1 } elseif ($Leaf.IndexOf($Needle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 2 } else { 0 }
            if ($Match -eq 0) { continue }
            $Rel = [IO.Path]::GetRelativePath($Base, $File)
            $Res = [System.Management.Automation.CompletionResult]::new($Leaf, $Leaf, 'ParameterValue', $Rel)
            if ($Match -eq 1) { $PrefixHits.Add($Res) } else { $SubHits.Add($Res) }
          }
        } catch { $null = $_ }
      }
      ($PrefixHits | Sort-Object ListItemText)
      ($SubHits | Sort-Object ListItemText)
    })]
  [string[]]$Container = @()
)
$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '../..'))
$TestPath = Join-Path $Root ($Component -eq 'Core' ? 'Core/Tests' : 'Modules/Dumplings.Plugins/Tests')
if (!(Test-Path -LiteralPath $TestPath -PathType Container)) {
  throw "Regression suite not found: $TestPath"
}
$Output = New-Item -Path (Join-Path -Path $Root -ChildPath 'Outputs/Tests') -ItemType Directory -Force
$OldOffline = $env:DUMPLINGS_TEST_OFFLINE
$OldFixtureRoot = $env:DUMPLINGS_TEST_FIXTURE_ROOT
$TemporaryFixtures = $null
try {
  if ($Offline) {
    $env:DUMPLINGS_TEST_OFFLINE = '1'
    if (-not $OldFixtureRoot) {
      $TemporaryFixtures = [IO.Directory]::CreateTempSubdirectory('Dumplings-Offline-').FullName
      $env:DUMPLINGS_TEST_FIXTURE_ROOT = $TemporaryFixtures
    }
  }
  $ModulesLockPath = Join-Path -Path $PSScriptRoot -ChildPath 'Modules.psd1'
  $ModulesLock = Import-PowerShellDataFile -LiteralPath $ModulesLockPath
  $PesterSpec = @($ModulesLock.Modules | Where-Object { $_.Name -eq 'Pester' }) | Select-Object -First 1
  if (-not $PesterSpec -or -not $PesterSpec.Version) {
    throw "Pester version is not pinned in $ModulesLockPath."
  }
  $MinPesterVersion = [version]$PesterSpec.Version
  $HadOlderLoadedPester = @(Get-Module -Name Pester | Where-Object { $_.Version -lt $MinPesterVersion }).Count -gt 0
  if ($HadOlderLoadedPester) {
    Remove-Module -Name Pester -Force
  }
  try {
    Import-Module -Name Pester -MinimumVersion $MinPesterVersion -ErrorAction Stop
  } catch {
    $Guidance = if ($HadOlderLoadedPester) {
      "An older Pester version was already loaded in this session and its .NET assemblies cannot be unloaded in-process; rerun in a fresh 'pwsh -NoProfile' session with Pester $MinPesterVersion or later installed (Install-PSResource -Name Pester -Version $MinPesterVersion)."
    } else {
      "Install it with: Install-PSResource -Name Pester -Version $MinPesterVersion."
    }
    throw "Pester $MinPesterVersion or later (pinned in $ModulesLockPath) is required to run regressions. $Guidance Original error: $($_.Exception.Message)"
  }
  $Configuration = New-PesterConfiguration
  $RunPaths = @($TestPath) + @(if ($Component -eq 'Plugins') {
      Get-ChildItem -LiteralPath (Join-Path $Root 'Modules/Dumplings.Plugins/Plugins') -Directory |
        ForEach-Object { Join-Path $_.FullName 'Tests' } | Where-Object { Test-Path -LiteralPath $_ -PathType Container }
    })
  if ($Container.Count -gt 0) {
    $Matched = @(foreach ($Dir in $RunPaths) {
        Get-ChildItem -LiteralPath $Dir -Filter '*.Tests.ps1' -Recurse -File | Where-Object {
          $Leaf = $_.Name
          @($Container | Where-Object { $Leaf -ieq $_ -or $Leaf -like $_ }).Count -gt 0
        } | ForEach-Object FullName
      })
    if ($Matched.Count -eq 0) { throw "No test containers matched: $($Container -join ', ')." }
    $Configuration.Run.Path = $Matched
  } else {
    $Configuration.Run.Path = $RunPaths
  }
  $Configuration.Run.PassThru = $true
  $Configuration.TestResult.Enabled = $true
  $Configuration.TestResult.OutputPath = Join-Path $Output "$Component.xml"
  if ($Offline -and $Component -eq 'Plugins') { $Configuration.Filter.Tag = @('Unit') }
  $Configuration.Filter.ExcludeTag = if ($Offline) { @('Live', 'RealFixture') } else { @('Live') }
  $Result = Invoke-Pester -Configuration $Configuration
  if ($Result.FailedCount -or $Result.FailedContainersCount -or $Result.PassedCount -eq 0) { throw "$TestPath regression tests failed or no tests ran." }
} finally {
  $env:DUMPLINGS_TEST_OFFLINE = $OldOffline
  $env:DUMPLINGS_TEST_FIXTURE_ROOT = $OldFixtureRoot
  if ($TemporaryFixtures) { Remove-Item -LiteralPath $TemporaryFixtures -Recurse -Force }
}
