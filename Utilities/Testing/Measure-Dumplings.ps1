#Requires -Version 7.4
<#
.SYNOPSIS
  Benchmark isolated imports, synthetic runner graphs, manifest updates, or static parsers.
.PARAMETER RepositoryPath
  Checkout to measure, allowing the same harness to compare a baseline checkout.
.PARAMETER Samples
  Number of independent processes per workload.
.PARAMETER WorkerCount
  Worker counts for runner workloads; defaults to one and four.
.PARAMETER Scenario
  Workloads to run. Parser requires an explicit local fixture and Get-*Info command.
.PARAMETER InstallerPath
  Optional trusted static fixture. It is never executed.
.PARAMETER PresetPath
  Preset to import for non-scheduler workloads. Required for Parser.
.PARAMETER ParserCommand
  Public Get-*Info function for static fixture analysis.
.PARAMETER OutputPath
  JSON measurement artifact. Temporary roots and child output are removed afterward.
#>
param (
  [string]$RepositoryPath = (Join-Path $PSScriptRoot '..' '..'),
  [ValidateRange(1, 20)][int]$Samples = 3,
  [int[]]$WorkerCount = @(1, 4),
  [ValidateScript({ $_ -in @('Import', 'Independent', 'Dependencies', 'Manifest', 'Parser') })]
  [ArgumentCompleter({
      param($CommandName, $ParameterName, $WordToComplete, $CommandAst, $FakeBoundParameters)
      $Needle = ([string]$WordToComplete).Trim("'", '"')
      foreach ($Item in @(
          @{ Name = 'Import'; Tip = 'Measure cold plugin load-plan import timing and working set' }
          @{ Name = 'Independent'; Tip = 'Measure 17 independent synthetic tasks across worker counts' }
          @{ Name = 'Dependencies'; Tip = 'Measure 17 dependency-chained synthetic tasks across worker counts' }
          @{ Name = 'Manifest'; Tip = 'Measure in-memory WinGet manifest update workload' }
          @{ Name = 'Parser'; Tip = 'Measure one static installer parser command against -InstallerPath' }
        )) {
        if ($Needle.Length -eq 0 -or $Item.Name.StartsWith($Needle, [StringComparison]::OrdinalIgnoreCase)) {
          [System.Management.Automation.CompletionResult]::new($Item.Name, $Item.Name, 'ParameterValue', $Item.Tip)
        }
      }
    })]
  [string[]]$Scenario = @('Import', 'Independent', 'Dependencies', 'Manifest'),

  [ArgumentCompleter({
      param($CommandName, $ParameterName, $WordToComplete, $CommandAst, $FakeBoundParameters)
      $Needle = ([string]$WordToComplete).Trim("'", '"')
      $BaseDir = $PWD.ProviderPath
      $SearchDir = $BaseDir; $Prefix = ''; $FileNeedle = $Needle
      $LastSep = $Needle.LastIndexOfAny([char[]]@('\', '/'))
      if ($LastSep -ge 0) {
        $DirPart = $Needle.Substring(0, $LastSep + 1)
        $FileNeedle = $Needle.Substring($LastSep + 1)
        $CandidateDir = if ([IO.Path]::IsPathRooted($DirPart)) { $DirPart } else { Join-Path $BaseDir $DirPart }
        if (-not [IO.Directory]::Exists($CandidateDir)) { return }
        $SearchDir = $CandidateDir; $Prefix = $DirPart
      }
      if (-not [IO.Directory]::Exists($SearchDir)) { return }
      $Allowed = [Collections.Generic.HashSet[string]]::new([string[]]@('.exe', '.msi', '.msix', '.msixbundle', '.appx', '.appxbundle', '.zip', '.7z', '.cab'), [StringComparer]::OrdinalIgnoreCase)
      $PrefixHits = [Collections.Generic.List[object]]::new(); $SubHits = [Collections.Generic.List[object]]::new()
      foreach ($File in [IO.Directory]::EnumerateFiles($SearchDir)) {
        if (-not $Allowed.Contains([IO.Path]::GetExtension($File))) { continue }
        $Leaf = [IO.Path]::GetFileName($File)
        $Rel = $Prefix + $Leaf
        $Match = if ($FileNeedle.Length -eq 0) { 1 } elseif ($Leaf.StartsWith($FileNeedle, [StringComparison]::OrdinalIgnoreCase)) { 1 } elseif ($Leaf.IndexOf($FileNeedle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 2 } else { 0 }
        if ($Match -eq 0) { continue }
        $Quoted = ($Rel[0] -eq '#' -or $Rel -match '[\s''"`;(){}$,@&|<>]') ? ("'" + $Rel.Replace("'", "''") + "'") : $Rel
        $Res = [System.Management.Automation.CompletionResult]::new($Quoted, $Leaf, 'ParameterValue', "$Rel (installer fixture)")
        if ($Match -eq 1) { $PrefixHits.Add($Res) } else { $SubHits.Add($Res) }
      }
      ($PrefixHits | Sort-Object ListItemText)
      ($SubHits | Sort-Object ListItemText)
    })]
  [string]$InstallerPath,

  [ArgumentCompleter({
      param($CommandName, $ParameterName, $WordToComplete, $CommandAst, $FakeBoundParameters)
      $Needle = ([string]$WordToComplete).Trim("'", '"')
      $BaseDir = $PWD.ProviderPath
      $SearchDir = $BaseDir; $Prefix = ''; $FileNeedle = $Needle
      $LastSep = $Needle.LastIndexOfAny([char[]]@('\', '/'))
      if ($LastSep -ge 0) {
        $DirPart = $Needle.Substring(0, $LastSep + 1)
        $FileNeedle = $Needle.Substring($LastSep + 1)
        $CandidateDir = if ([IO.Path]::IsPathRooted($DirPart)) { $DirPart } else { Join-Path $BaseDir $DirPart }
        if (-not [IO.Directory]::Exists($CandidateDir)) { return }
        $SearchDir = $CandidateDir; $Prefix = $DirPart
      }
      if (-not [IO.Directory]::Exists($SearchDir)) { return }
      $PrefixHits = [Collections.Generic.List[object]]::new(); $SubHits = [Collections.Generic.List[object]]::new()
      foreach ($File in [IO.Directory]::EnumerateFiles($SearchDir)) {
        $Ext = [IO.Path]::GetExtension($File)
        if ($Ext -ine '.yaml' -and $Ext -ine '.yml') { continue }
        $Leaf = [IO.Path]::GetFileName($File)
        $Rel = $Prefix + $Leaf
        $Match = if ($FileNeedle.Length -eq 0) { 1 } elseif ($Leaf.StartsWith($FileNeedle, [StringComparison]::OrdinalIgnoreCase)) { 1 } elseif ($Leaf.IndexOf($FileNeedle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 2 } else { 0 }
        if ($Match -eq 0) { continue }
        $Quoted = ($Rel[0] -eq '#' -or $Rel -match '[\s''"`;(){}$,@&|<>]') ? ("'" + $Rel.Replace("'", "''") + "'") : $Rel
        $Res = [System.Management.Automation.CompletionResult]::new($Quoted, $Leaf, 'ParameterValue', "$Rel (YAML preset file)")
        if ($Match -eq 1) { $PrefixHits.Add($Res) } else { $SubHits.Add($Res) }
      }
      ($PrefixHits | Sort-Object ListItemText)
      ($SubHits | Sort-Object ListItemText)
    })]
  [string]$PresetPath,

  [ValidatePattern('^Get-[A-Za-z0-9]+Info$')]
  [ArgumentCompleter({
      param($CommandName, $ParameterName, $WordToComplete, $CommandAst, $FakeBoundParameters)
      $BaseDir = if ($FakeBoundParameters.ContainsKey('RepositoryPath') -and [IO.Directory]::Exists([string]$FakeBoundParameters['RepositoryPath'])) {
        [string]$FakeBoundParameters['RepositoryPath']
      } else {
        $PWD.ProviderPath
      }
      $PluginsDir = Join-Path $BaseDir 'Modules/Dumplings.Plugins/Plugins'
      if (-not [IO.Directory]::Exists($PluginsDir)) { return }
      $Needle = ([string]$WordToComplete).Trim("'", '"')
      $HasWild = [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($Needle)
      $Seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
      $PrefixHits = [Collections.Generic.List[object]]::new(); $SubHits = [Collections.Generic.List[object]]::new()
      try {
        foreach ($Dir in [IO.Directory]::EnumerateDirectories($PluginsDir, 'Installer.*')) {
          $Family = [IO.Path]::GetFileName($Dir)
          $LibDir = Join-Path $Dir 'Libraries/Installers'
          if (-not [IO.Directory]::Exists($LibDir)) { continue }
          foreach ($Mod in [IO.Directory]::EnumerateFiles($LibDir, '*.psm1')) {
            foreach ($Line in [IO.File]::ReadLines($Mod)) {
              if ($Line -cmatch '^function\s+(?<Fn>Get-[A-Za-z0-9]+Info)\b') {
                $Fn = $Matches.Fn
                if (-not $Seen.Add($Fn)) { continue }
                $Match = if ($Needle.Length -eq 0) { 1 } elseif ($HasWild) { if ($Fn -like $Needle) { 1 } else { 0 } } elseif ($Fn.StartsWith($Needle, [StringComparison]::OrdinalIgnoreCase)) { 1 } elseif ($Fn.IndexOf($Needle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 2 } else { 0 }
                if ($Match -eq 0) { continue }
                $Res = [System.Management.Automation.CompletionResult]::new($Fn, $Fn, 'ParameterValue', "Static installer info command ($Family)")
                if ($Match -eq 1) { $PrefixHits.Add($Res) } else { $SubHits.Add($Res) }
              }
            }
          }
        }
      } catch { $null = $_ }
      ($PrefixHits | Sort-Object ListItemText)
      ($SubHits | Sort-Object ListItemText)
    })]
  [string]$ParserCommand,

  [string]$OutputPath = (Join-Path $PWD 'Outputs' 'benchmark.json')
)
$ErrorActionPreference = 'Stop'
$RepositoryPath = (Resolve-Path -LiteralPath $RepositoryPath).ProviderPath
if ('Parser' -in $Scenario -and (-not $InstallerPath -or -not $ParserCommand -or -not $PresetPath)) { throw 'Parser benchmarking requires InstallerPath, ParserCommand and an explicit PresetPath.' }
if ($InstallerPath) { $InstallerPath = (Resolve-Path -LiteralPath $InstallerPath).ProviderPath }
if ($PresetPath) { $PresetPath = (Resolve-Path -LiteralPath $PresetPath).ProviderPath }
$Root = [IO.Directory]::CreateTempSubdirectory('Dumplings-Benchmark-').FullName
$Results = [Collections.Generic.List[object]]::new()
try {
  foreach ($Workload in $Scenario) {
    $Counts = if ($Workload -in 'Independent', 'Dependencies') { $WorkerCount } else { @(1) }
    foreach ($Workers in $Counts) {
      if ($Workers -lt 1) { throw 'WorkerCount must be positive.' }
      for ($Sample = 1; $Sample -le $Samples; $Sample++) {
        $Case = New-Item (Join-Path $Root "$Workload-$Workers-$Sample") -ItemType Directory
        $ResultPath = Join-Path $Case 'result.json'
        $preset = $PresetPath
        if ($Workload -in 'Independent', 'Dependencies') {
          # Older coordinators resolve worker libraries from the working root.
          # Copy Core outside the timed interval so both revisions see that layout.
          $CoreCopy = New-Item (Join-Path $Case 'Core') -ItemType Directory
          Get-ChildItem -LiteralPath (Join-Path $RepositoryPath 'Core') -Exclude '.git', 'Tests' | Copy-Item -Destination $CoreCopy -Recurse
          Set-Content (Join-Path $Case 'Preference.yaml') 'Timeout: 60'
          $preset = & "$PSScriptRoot/New-DumplingsTestPreset.ps1" -Path (Join-Path $Case 'Runner.yaml') -Store @{ checkout = "$RepositoryPath/Modules/Dumplings.Plugins" } -Plugin Task.Simple
          $TaskNames = if ($Workload -eq 'Dependencies') { @('#Provider', '#Fast') + @(1..6 | ForEach-Object { "AConsumer$_" }) + @(1..9 | ForEach-Object { "ZChain$_" }) }
          else { @('#Provider') + @(1..8 | ForEach-Object { "AConsumer$_" }) + @(1..8 | ForEach-Object { "ZIndependent$_" }) }
          foreach ($TaskName in $TaskNames) {
            $TaskRoot = New-Item (Join-Path $Case 'Tasks' $TaskName) -ItemType Directory -Force
            $Config = "Type: SimpleTask`nDelay: $(if ($TaskName -eq '#Provider') { 700 } else { 80 })"
            if ($Workload -eq 'Dependencies' -and $TaskName.StartsWith('AConsumer')) { $Config += "`nDependsOn: ['#Provider']" }
            if ($TaskName.StartsWith('ZChain')) {
              $Position = [int]$TaskName.Substring(6)
              $Dependency = if ($Position -eq 1) { '#Fast' } else { "ZChain$($Position - 1)" }
              $Config += "`nDependsOn: ['$Dependency']"
            }
            Set-Content (Join-Path $TaskRoot 'Config.yaml') $Config
            Set-Content (Join-Path $TaskRoot 'Script.ps1') 'param($Context) Start-Sleep -Milliseconds ([int]$Context.Config.Delay)'
          }
        } elseif (!$preset) {
          $preset = & "$PSScriptRoot/New-DumplingsTestPreset.ps1" -Path (Join-Path $Case 'Runner.yaml') -Store @{ checkout = "$RepositoryPath/Modules/Dumplings.Plugins" } -Plugin WinGet.Update
        }
        $ArgumentsPath = Join-Path $Case 'arguments.json'
        @{ Repository = $RepositoryPath; Case = $Case.FullName; Workload = $Workload; Workers = $Workers; Fixture = $InstallerPath; Parser = $ParserCommand; Preset = $preset; Result = $ResultPath } | ConvertTo-Json | Set-Content $ArgumentsPath
        $Child = @'
param($ArgumentsPath)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Arguments = Get-Content -LiteralPath $ArgumentsPath -Raw | ConvertFrom-Json
Set-Location -LiteralPath $Arguments.Case
$Watch = [Diagnostics.Stopwatch]::StartNew()
if ($Arguments.Workload -in 'Independent', 'Dependencies') {
  $Tasks = @(& (Join-Path $Arguments.Repository 'Core' 'Index.ps1') -PresetPath $Arguments.Preset -ThrottleLimit $Arguments.Workers -PassThru)
  if ($Tasks.Count -ne 17 -or @($Tasks | Where-Object { -not $_.InvocationSucceeded }).Count) { throw 'The benchmark did not execute all 17 synthetic tasks successfully.' }
} else {
  Import-Module powershell-yaml, (Join-Path $Arguments.Repository 'Core/Libraries/PluginStore.psm1')
  $Plan = Get-DumplingsPluginLoadPlan -Path $Arguments.Preset
  . Import-DumplingsPluginLoadPlan -Plan $Plan
  if ($Arguments.Workload -eq 'Manifest') {
    $Model = New-WinGetManifestModel -PackageIdentifier 'Example.Benchmark' -PackageVersion '1.0' -ManifestVersion '1.12.0' -InstallerDefaults ([ordered]@{}) -Installers @([ordered]@{ Architecture = 'x64'; InstallerType = 'exe'; InstallerUrl = 'https://example.invalid/old.exe'; InstallerSha256 = ('A' * 64) }) -DefaultLocalization ([ordered]@{ PackageLocale = 'en-US'; PackageName = 'Benchmark'; Publisher = 'Example'; License = 'MIT'; ShortDescription = 'Benchmark' }) -Localizations @() -SourceFormat Memory
    $null = Update-WinGetManifest -Manifest $Model -PackageVersion '2.0' -InstallerEntries @([ordered]@{ Architecture = 'x64'; InstallerUrl = 'https://example.invalid/new.exe'; InstallerSha256 = ('B' * 64) }) -SkipInstallerAnalysis -Logger { param($Message, $Level) }
  } elseif ($Arguments.Workload -eq 'Parser') {
    $null = & $Arguments.Parser -Path $Arguments.Fixture
  }
}
$Watch.Stop()
@{ Milliseconds = $Watch.Elapsed.TotalMilliseconds; PeakWorkingSetBytes = [Diagnostics.Process]::GetCurrentProcess().PeakWorkingSet64 } | ConvertTo-Json | Set-Content -LiteralPath $Arguments.Result
'@
        $ChildPath = Join-Path $Case 'measure.ps1'
        Set-Content -LiteralPath $ChildPath $Child
        $StartInfo = [Diagnostics.ProcessStartInfo]::new((Get-Command pwsh).Source)
        $StartInfo.UseShellExecute = $false
        $StartInfo.CreateNoWindow = $true
        $StartInfo.RedirectStandardOutput = $true
        $StartInfo.RedirectStandardError = $true
        foreach ($Argument in '-NoProfile', '-NonInteractive', '-File', $ChildPath, $ArgumentsPath) { $StartInfo.ArgumentList.Add($Argument) }
        $Process = [Diagnostics.Process]::Start($StartInfo)
        try {
          $Stdout = $Process.StandardOutput.ReadToEndAsync()
          $Stderr = $Process.StandardError.ReadToEndAsync()
          if (-not $Process.WaitForExit(180000)) { $Process.Kill($true); throw 'Benchmark child timed out.' }
          if ($Process.ExitCode) { throw "Benchmark child failed: $($Stderr.GetAwaiter().GetResult()) $($Stdout.GetAwaiter().GetResult())" }
          $Measurement = Get-Content -LiteralPath $ResultPath -Raw | ConvertFrom-Json
          $Results.Add([pscustomobject]@{ Scenario = $Workload; Workers = $Workers; Sample = $Sample; Milliseconds = $Measurement.Milliseconds; PeakWorkingSetBytes = $Measurement.PeakWorkingSetBytes })
        } finally { $Process.Dispose() }
      }
    }
  }
  $OutputPath = [IO.Path]::GetFullPath($OutputPath, $PWD.Path)
  $null = New-Item ([IO.Path]::GetDirectoryName($OutputPath)) -ItemType Directory -Force
  $Results.ToArray() | ConvertTo-Json | Set-Content -LiteralPath $OutputPath
  $Results.ToArray()
} finally {
  # Root is the absolute directory returned by CreateTempSubdirectory, never caller input.
  Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction Continue
}
