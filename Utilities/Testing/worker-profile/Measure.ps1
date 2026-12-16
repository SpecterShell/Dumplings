#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[CmdletBinding()]
param (
  [string]$FixtureRoot,
  [string]$WinSCPReference,
  [string]$ManifestRepo,
  [string]$OutputDirectory,
  [switch]$ParserHeavy,
  [ValidateRange(1, 9)][int]$Rounds = 1,
  [switch]$IncludeParallel,
  [ValidateRange(30, 180)][int]$TimeoutSeconds = 120
)

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -ErrorAction Stop
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$parent = Split-Path -Parent $repo
if (!$FixtureRoot) { $FixtureRoot = Join-Path $parent 'Dumplings-TestFixtures' }
if (!$ManifestRepo) { $ManifestRepo = Join-Path $parent 'winget-pkgs' }
if (!$WinSCPReference) { $WinSCPReference = Join-Path $ManifestRepo 'manifests/w/WinSCP/WinSCP/6.5.5' }
$pilot = Join-Path $repo 'Conformance/task-migrations/html-dry-run'
$fixturePath = Join-Path $FixtureRoot 'Installers/Inno/WinSCP.WinSCP/6.5.6/WinSCP-6.5.6-Setup.exe'
$pin = '4488C493BAFCA6AF4E7AE54ED39CB71479E65DC192C4D1A471647BF9CB9D6DB0'
if ((Get-FileHash -LiteralPath $fixturePath).Hash -cne $pin) { throw "Incorrect cached WinSCP installer: $fixturePath" }
if (!$OutputDirectory) {
  $OutputDirectory = Join-Path $repo ('Sandbox/Evidence/worker-startup-profile/' + [datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ'))
}
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (Test-Path -LiteralPath $root) { throw "Evidence directory already exists: $root" }
$null = [IO.Directory]::CreateDirectory($root)
Write-Host "Evidence: $root"

$reference = Join-Path $root 'reference'
Copy-Item -LiteralPath (Join-Path $pilot reference) -Destination $reference -Recurse
$leaf = [IO.Directory]::CreateDirectory((Join-Path $reference 'manifests/w/WinSCP/WinSCP/6.5.5')).FullName
$pins = [ordered]@{}
foreach ($file in Get-ChildItem -LiteralPath $WinSCPReference -File -Filter 'WinSCP.WinSCP*.yaml') {
  $pins[$file.Name] = (Get-FileHash -LiteralPath $file.FullName).Hash
  Copy-Item -LiteralPath $file.FullName -Destination $leaf
}
if ($pins.Count -ne 4) { throw 'Expected the four WinSCP.WinSCP 6.5.5 reference manifests.' }
$installerPath = Join-Path $leaf 'WinSCP.WinSCP.installer.yaml'
$model = Get-Content -LiteralPath $installerPath -Raw | ConvertFrom-Yaml -Ordered
$model.Installers = @($model.Installers | Where-Object { $_.Scope -ceq 'user' -and $_.InstallerType -ceq 'inno' })
if ($model.PackageVersion -cne '6.5.5' -or $model.Installers.Count -ne 1) { throw 'Expected a single 6.5.5 user-scope Inno reference.' }
$model | ConvertTo-Yaml -OutFile $installerPath -Force

$abc = Get-Content -LiteralPath (Join-Path $repo 'Conformance/task-decisions/tracked.v1.json') -Raw | ConvertFrom-Json -AsHashtable
$validator = @($abc.cases | Where-Object id -CEQ 'validator-match')[0]
$cases = [ordered]@{
  'ABC.PowerExtension' = @{
    Kind = 'Validator'; Url = $abc.baseline.Installer[0].InstallerUrl; ETag = $validator.etag; UserAgent = $abc.userAgent
    Prior = $abc.baseline; ExpectedVersion = '2.0'; Decision = 'Unchanged'; Io = @('ETag fixture')
  }
  'HP.HPCMSL'          = @{
    Kind = 'HTML'; Url = 'https://downloads.example.invalid/cmsl/hp-cmsl-1.9.2.exe'
    Prior = @{ Version = '1.9.1'; Installer = @(@{ InstallerUrl = 'https://hpia.hpcloud.hp.com/downloads/cmsl/hp-cmsl-1.9.1.exe' }); Locale = @() }
    ExpectedVersion = '1.9.2'; Decision = 'Updated'; Io = @('download', 'changelog')
  }
  'WinSCP.WinSCP'      = @{
    Kind = 'Cached'; Parser = 'Inno Setup'; Fixture = $fixturePath; Pin = $pin; Url = 'https://sourceforge.net/projects/winscp/files/WinSCP/6.5.6/WinSCP-6.5.6-Setup.exe/download'
    Prior = @{ Version = '6.5.5'; Installer = @(@{ InstallerUrl = $model.Installers[0].InstallerUrl }); Locale = @() }
    ExpectedVersion = '6.5.6'; Decision = 'Updated'; Io = @()
  }
}

if ($ParserHeavy) {
  $cases.Remove('ABC.PowerExtension')
  $cases.Remove('HP.HPCMSL')
  $catalog = Import-Csv -LiteralPath (Join-Path $repo 'Utilities/Testing/Data/fixture-catalog.csv')
  foreach ($sample in @(
      @{ Id = 'Obsidian.Obsidian'; Parser = 'NSIS'; Scope = 'user'; Previous = '1.12.4'; Version = '1.12.7'; Asset = 'Obsidian-1.12.7.exe'; ProductCode = 'bd400747-f0c1-5638-a859-982036102edf' }
      @{ Id = 'FxSound.FxSound'; Parser = 'Advanced Installer'; Scope = 'machine'; Previous = '1.2.7.0'; Version = '1.2.10.0'; Asset = 'fxsound_setup-1.2.10.0.exe'; ProductCode = '{3EE30B3D-8CA9-435C-BFB5-70DE367321B3}' }
    )) {
    $record = @($catalog.Where({ $_.RelativePath.EndsWith("/$($sample.Id)/$($sample.Version)/$($sample.Asset)") }))
    if ($record.Count -ne 1 -or !$record[0].RecordedSha256 -or !$record[0].SourceUrl) { throw "Missing unique pinned fixture for $($sample.Id)" }
    $record = $record[0]
    $file = Join-Path $FixtureRoot $record.RelativePath
    if ((Get-FileHash -LiteralPath $file).Hash -cne $record.RecordedSha256) { throw "Incorrect fixture: $file" }
    $rel = 'manifests/{0}/{1}/{2}' -f $sample.Id.Substring(0, 1).ToLowerInvariant(), $sample.Id.Replace('.', '/'), $sample.Previous
    $ref = [IO.Directory]::CreateDirectory((Join-Path $reference $rel)).FullName
    foreach ($yaml in Get-ChildItem -LiteralPath (Join-Path $ManifestRepo $rel) -File -Filter '*.yaml') {
      $pins["$rel/$($yaml.Name)"] = (Get-FileHash -LiteralPath $yaml.FullName).Hash
      Copy-Item -LiteralPath $yaml.FullName -Destination $ref
    }
    $path = Join-Path $ref "$($sample.Id).installer.yaml"
    $m = Get-Content -LiteralPath $path -Raw | ConvertFrom-Yaml -Ordered
    $m.Installers = @($m.Installers.Where({ $_.Architecture -ceq 'x64' -and ($_.Scope ?? $m.Scope) -ceq $sample.Scope }))
    if ($m.Installers.Count -ne 1 -or $m.PackageVersion -cne $sample.Previous) { throw "Unexpected reference shape: $path" }
    $m | ConvertTo-Yaml -OutFile $path -Force
    $cases[$sample.Id] = @{
      Kind = 'Cached'; Parser = $sample.Parser; Fixture = $file; Pin = $record.RecordedSha256; Url = $record.SourceUrl
      Prior = @{ Version = $sample.Previous; Installer = @(@{ InstallerUrl = $m.Installers[0].InstallerUrl }); Locale = @() }
      ExpectedVersion = $sample.Version; ProductCode = $sample.ProductCode; ManifestCount = @(Get-ChildItem $ref -Filter '*.yaml').Count; Decision = 'Updated'; Io = @()
    }
  }
}

$rows = @(
  @{ name = 'Task.Package'; id = 'Task.Package'; bind = @{ publish = @('offline-pub') } }
  @{ name = 'WinGet.Repository.Local'; id = 'offline-reference-repo'; config = @{ Path = $reference; ManifestPath = 'manifests' } }
  @{ name = 'WinGet.Publication'; id = 'offline-pub'; config = @{ Mode = 'Commit'; Branch = 'master' }; bind = @{ read = 'offline-reference-repo'; write = 'Probe.WorkerProfile' } }
  @{ name = 'Content.Html' }
  @{ name = 'Content.Format' }
  @{ id = 'Installer.Toolkit'; name = 'Installer.Toolkit' }
  @{ id = 'Installer.PE'; name = 'Installer.PE' }
  @{ id = 'msi'; name = 'Installer.MSI' }
  @{ id = 'Installer.Inno'; name = 'Installer.Inno' }
  @{ id = 'Installer.NSIS'; name = 'Installer.NSIS' }
  @{ id = 'Installer.AdvancedInstaller'; name = 'Installer.AdvancedInstaller'; bind = @{ 'installer.msi' = 'msi' } }
)
$plugins = @($rows | ForEach-Object { $_.name })
$stage = (& "$repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin $plugins -Destination (Join-Path $root stage)).FullName
$probeRoot = Join-Path $root 'ProbeStore'
$owner = Join-Path $probeRoot 'Plugins/Probe.WorkerProfile'
$hooks = [IO.Directory]::CreateDirectory((Join-Path $owner 'Hooks')).FullName
$descriptor = Join-Path $owner 'Plugin.psd1'
[IO.File]::WriteAllText($descriptor, @'
@{
  Id = 'Probe.WorkerProfile'
  Version = '0.1.0'
  Description = 'Observe worker startup and package task execution.'
  License = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies = @('WinGet.Update')
  Modules = @()
  Runtime = 'Runtime.ps1'
}
'@ + [Environment]::NewLine)
foreach ($name in 'WorkerStarting', 'BeforeTask', 'TaskCompleted') {
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot "$name.ps1") -Destination $hooks
}
[IO.File]::WriteAllText((Join-Path $owner 'Runtime.ps1'), @'
#Requires -Version 7.6
$HookDir = Join-Path $PSScriptRoot 'Hooks'
@{
  Provides = @('winget.repository.write')
  Requires = @{ read = @{ Capability = 'winget.repository.read' } }
  Apply = {
    param($Context)
    $Dir = $HookDir
    $Reader = $Context.Services['read']
    $Desc = @{ Kind = 'GitHub'; Owner = 'offline'; Repository = 'winget-pkgs'; RepositoryId = 1; ManifestPath = 'manifests' }
    $Writer = [pscustomobject]@{}
    $Writer | Add-Member -MemberType ScriptMethod -Name GetDescriptor -Value { $Desc.Clone() }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value { $Desc.Clone() }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetHead -Value { param($Ref) @{ Sha = '1' * 40; TreeSha = '2' * 40 } } -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name ReadManifestsAt -Value { param($Id, $Ver, $Rev) $Reader.ReadManifests($Id, $Ver) }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetVersionsAt -Value { param($Id, $Rev) $Reader.GetVersions($Id) }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name ReadVersionFiles -Value {
      param($Id, $Ver, $Rev)
      $Res = $Reader.ReadManifests($Id, $Ver)
      if ($Res.Status -cne 'Found') { return [string[]]@() }
      $Leaf = Get-WinGetGitHubPackagePath -PackageIdentifier $Id -PackageVersion $Ver -RootPath 'manifests'
      $Paths = [Collections.Generic.List[string]]::new()
      $Paths.Add("$Leaf/$Id.yaml")
      if ($Res.Documents.Installer) { $Paths.Add("$Leaf/$Id.installer.yaml") }
      foreach ($Loc in $Res.Documents.Locale.get_Keys()) { $Paths.Add("$Leaf/$Id.locale.$Loc.yaml") }
      return [string[]]$Paths.ToArray()
    }.GetNewClosure() -Force
    $Context.Provide('winget.repository.write', $Writer)
    $Context.On('worker:starting', { param($EventContext) & (Join-Path $Dir 'WorkerStarting.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('task:before', { param($EventContext) & (Join-Path $Dir 'BeforeTask.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('task:completed', { param($EventContext) & (Join-Path $Dir 'TaskCompleted.ps1') -Context $EventContext }.GetNewClosure())
  }.GetNewClosure()
}
'@ + [Environment]::NewLine)
Copy-Item -LiteralPath (Join-Path $repo 'LICENSE'), (Join-Path $PSScriptRoot 'README.md') -Destination $owner
$stores = [ordered]@{ stage = $stage; probe = $probeRoot }
$rows += @{ id = 'Probe.WorkerProfile'; name = 'Probe.WorkerProfile'; bind = @{ read = 'offline-reference-repo' } }
$runnerPreset = & "$repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path (Join-Path $root 'Runner.yaml') -Store $stores -Row $rows
Import-Module "$repo/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
$plan = Get-DumplingsPluginLoadPlan -Path $runnerPreset
$runner = Join-Path $repo 'Core/Index.ps1'
$descriptorPins = [ordered]@{}
$parserPins = [ordered]@{}
foreach ($entry in $plan.Entries) {
  $path = Join-Path $entry.Directory 'Plugin.psd1'
  $descriptorPins[[IO.Path]::GetRelativePath($root, $path).Replace('\', '/')] = (Get-FileHash -LiteralPath $path).Hash
  if ($entry.Id -in 'Installer.Inno', 'Installer.NSIS', 'Installer.AdvancedInstaller', 'Installer.MSI') {
    foreach ($file in Get-ChildItem -LiteralPath $entry.Directory -File -Recurse | Sort-Object FullName) {
      $parserPins[[IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')] = (Get-FileHash -LiteralPath $file.FullName).Hash
    }
  }
}
$options = [ordered]@{
  Host = $PSVersionTable.PSVersion.ToString(); CoreCheckout = (git -C "$repo/Core" rev-parse HEAD)
  PackageModuleCheckout   = (git -C "$repo/Modules/Dumplings.Plugins" rev-parse HEAD)
  CoreIndexSha256         = (Get-FileHash -LiteralPath $runner).Hash
  CoreWorkerSha256        = (Get-FileHash -LiteralPath (Join-Path $repo 'Core/Worker.ps1')).Hash
  RunnerPresetSha256      = (Get-FileHash -LiteralPath $runnerPreset).Hash
  PluginDescriptorsSha256 = $descriptorPins
  ParserFilesSha256       = $parserPins
  FixtureSha256 = @($cases.Values | Where-Object Pin | ForEach-Object Pin); ReferenceSha256 = $pins; ParserHeavy = [bool]$ParserHeavy; Rounds = $Rounds; IncludeParallel = [bool]$IncludeParallel; TimeoutSeconds = $TimeoutSeconds
}
$options | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $root 'settings.json')

function Invoke-Profile ([string]$Label, [string[]]$Names, [int]$Workers) {
  $project = [IO.Directory]::CreateDirectory((Join-Path $root $Label)).FullName
  Copy-Item -LiteralPath (Join-Path $pilot pages) -Destination $project -Recurse
  @{
    Dry = $true; EnableWrite = $false; EnableSubmit = $true; EnableMessage = $false
    LocalRepoPath = $reference; WinGetOriginRepoOwner = 'offline'; ProfileUserAgent = $abc.userAgent; Timeout = $TimeoutSeconds
  } | ConvertTo-Yaml -OutFile (Join-Path $project 'Preference.yaml')
  $states = @{}
  foreach ($name in $Names) {
    $case = $cases[$name]
    $task = [IO.Directory]::CreateDirectory((Join-Path $project "Tasks/$name")).FullName
    if ($case.Parser) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'CachedUpdate.ps1') -Destination (Join-Path $task 'Script.ps1') }
    else { Copy-Item -LiteralPath (Join-Path $repo "Tasks/$name/Script.ps1") -Destination $task }
    @{ Type = 'PackageTask'; WinGetIdentifier = $name; SkipInstallerAnalysis = !$case.Parser } |
      ConvertTo-Yaml -OutFile (Join-Path $task 'Config.yaml')
    $state = Join-Path $task 'Log_1.yaml'
    @{ StateFormat = 2; State = $case.Prior } | ConvertTo-Yaml -OutFile $state
    $states[$state] = (Get-FileHash -LiteralPath $state).Hash
    $cached = if ($case.Kind -ne 'Validator') {
      $path = Join-Path $task 'cached-setup.exe'
      if ($case.Parser) { Copy-Item -LiteralPath $case.Fixture -Destination $path }
      else { [IO.File]::WriteAllText($path, 'synthetic HP.HPCMSL 1.9.2 installer bytes') }
      $path
    }
    @{ Kind = $case.Kind; Url = $case.Url; ETag = $case.ETag; UserAgent = $case.UserAgent; LocalFile = $cached; ExpectedVersion = $case.ExpectedVersion } |
      ConvertTo-Json | Set-Content -LiteralPath (Join-Path $task 'Fixture.json')
  }

  Write-Host "$Label ($Workers worker(s), $($Names.Count) task(s))"
  $start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.WorkingDirectory = $project
  $start.RedirectStandardOutput = $start.RedirectStandardError = $true
  foreach ($key in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN', 'TG_BOT_TOKEN', 'TG_CHAT_ID', 'MT_BOT_TOKEN', 'MT_ROOM_ID', 'NO_PROXY') {
    $null = $start.Environment.Remove($key)
  }
  foreach ($key in 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY') { $start.Environment[$key] = 'http://127.0.0.1:1' }
  foreach ($argument in '-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'Run-Core.ps1'), $runner, $runnerPreset, $Workers, $Names.Count) {
    $start.ArgumentList.Add([string]$argument)
  }
  $timer = [Diagnostics.Stopwatch]::StartNew()
  $process = [Diagnostics.Process]::Start($start)
  try {
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $timedOut = !$process.WaitForExit($TimeoutSeconds * 1000)
    if ($timedOut) { $process.Kill($true); $process.WaitForExit() }
    $wallMs = $timer.Elapsed.TotalMilliseconds
    $logPath = Join-Path $project 'runner.log'
    @($stdout.GetAwaiter().GetResult(), $stderr.GetAwaiter().GetResult()) | Set-Content -LiteralPath $logPath
    if ($timedOut -or $process.ExitCode) { throw "Profile failed or timed out: $logPath" }
  } finally { $process.Dispose() }

  foreach ($state in $states.Keys) {
    if ((Get-FileHash -LiteralPath $state).Hash -cne $states[$state]) { throw "State changed: $state" }
    if (@(Get-ChildItem -LiteralPath (Split-Path -Parent $state) -File -Filter 'Log_*.yaml').Count -ne 1) { throw "State log written: $state" }
  }
  $outputs = Join-Path $project Outputs
  $performance = Get-Content -LiteralPath "$outputs/performance.json" -Raw | ConvertFrom-Json
  $workersObserved = @(Get-ChildItem -LiteralPath $outputs -Filter 'worker-*.json' -File | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json })
  $tasks = @(Get-ChildItem -LiteralPath $outputs -Filter 'task-*.json' -File | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json })
  $expectedParsers = @(foreach ($name in $Names) { if ($cases[$name].Parser) { $cases[$name].Parser } })
  $parsers = @($performance.Parsers | Where-Object { $_ })
  if ($workersObserved.Count -ne $Workers -or @($workersObserved.Runspace | Sort-Object -Unique).Count -ne $Workers -or
    @($workersObserved.Process | Sort-Object -Unique).Count -ne 1 -or
    $tasks.Count -ne $Names.Count -or (($parsers.Parser | Sort-Object) -join ',') -cne (($expectedParsers | Sort-Object) -join ',') -or
    ($performance.Stages | Where-Object Stage -CEQ 'Imports').Count -ne $Workers -or
    ($performance.Stages | Where-Object Stage -CEQ 'TaskExecution').Count -ne $Names.Count -or
    ($performance.Stages.Stage -contains 'Download')) { throw "Unexpected worker, parser or download coverage: $outputs" }
  foreach ($parser in $parsers) { if ($parser.Count -ne 1 -or $parser.Milliseconds -le 0) { throw "Expected one timed $($parser.Parser) parse: $outputs" } }
  foreach ($row in $tasks) {
    $case = $cases[$row.Task]
    $emit = $case.Decision -eq 'Updated'
    $manifestRoot = Join-Path $outputs "WinGet/$($row.Task)/offline-pub"
    $files = @(if (Test-Path -LiteralPath $manifestRoot) { Get-ChildItem -LiteralPath $manifestRoot -File -Filter '*.yaml' })
    if ($row.Task -notin $Names -or $row.Outcome -cne 'Succeeded' -or $row.Decision -cne $case.Decision -or $row.Version -cne $case.ExpectedVersion -or
      ($row.Io -join '|') -cne ($case.Io -join '|') -or $row.DryReturns -ne [int]$emit -or $files.Count -ne (($case.ManifestCount ?? 4) * [int]$emit) -or
      $row.Runspace -notin $workersObserved.Runspace) { throw "Unexpected task outcome: $($row.Task) in $outputs" }
    if ($Workers -eq 1 -and [bool]$row.Parsing -ne [bool]$case.Parser) { throw "Unexpected serial parser attribution: $($row.Task)" }
    if ($case.Parser) {
      $manifest = Get-Content -LiteralPath (Join-Path $manifestRoot "$($row.Task).installer.yaml") -Raw | ConvertFrom-Yaml
      if (@($manifest.Installers).Count -ne 1 -or ($manifest.Installers[0].InstallerSha256 ?? $manifest.InstallerSha256) -cne $case.Pin -or
        ($case.ProductCode -and ($manifest.Installers[0].ProductCode ?? $manifest.ProductCode) -ine $case.ProductCode)) {
        throw "Dry manifest does not identify the cached installer: $manifestRoot"
      }
    }
  }
  if ($Workers -eq 1 -and (($tasks.Position | Sort-Object) -join ',') -cne ((1..$Names.Count) -join ',')) { throw "Did not reuse one serial worker: $outputs" }
  [ordered]@{ Scenario = $Label; Workers = $Workers; WallMs = $wallMs; Core = $performance; WorkersObserved = $workersObserved; Tasks = $tasks; Evidence = $outputs }
}

$results = [Collections.Generic.List[object]]::new()
$report = Join-Path $root 'measurements.json'
for ($i = 0; $i -lt $Rounds; $i++) {
  $suffix = if ($i) { "-round$($i+1)" } else { '' }
  $layouts = @('fresh', 'reuse-serial')
  if ($IncludeParallel) { $layouts += 'within-run-two-workers' }
  for ($j = 0; $j -lt $layouts.Count; $j++) {
    $layout = $layouts[($j + $i) % $layouts.Count]
    if ($layout -ceq 'fresh') {
      foreach ($name in $cases.Keys) { $results.Add((Invoke-Profile "fresh-$name$suffix" @($name) 1)) }
    } else {
      $workers = if ($layout -ceq 'reuse-serial') { 1 } else { 2 }
      $results.Add((Invoke-Profile "$layout$suffix" @($cases.Keys) $workers))
    }
    ConvertTo-Json -InputObject $results.ToArray() -Depth 12 | Set-Content -LiteralPath $report
  }
}
foreach ($case in $cases.Values) { if ($case.Pin -and (Get-FileHash -LiteralPath $case.Fixture).Hash -cne $case.Pin) { throw "The fixture depot changed: $($case.Fixture)" } }
$null = & (Join-Path $PSScriptRoot 'Compare-Manifests.ps1') -Run $root
& (Join-Path $PSScriptRoot 'Get-RoundTiming.ps1') -Run $root | Export-Csv -LiteralPath (Join-Path $root 'timings.csv') -NoTypeInformation
Write-Output $report
