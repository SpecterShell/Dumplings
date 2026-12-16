#Requires -Version 7.6
param (
  [Parameter(Mandatory)][string]$Repository,
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$ModeRoot,
  [Parameter(Mandatory)][string]$Plan,
  [Parameter(Mandatory)][ValidateSet(1, 2)][int]$Workers
)

$ErrorActionPreference = 'Stop'
foreach ($name in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GITHUB_TOKEN', 'GH_TOKEN', 'TG_BOT_TOKEN', 'TG_CHAT_ID', 'MT_BOT_TOKEN', 'MT_ROOM_ID') {
  Remove-Item -LiteralPath "Env:$name" -ErrorAction Ignore
}
# In addition to checked worker doubles, deny ordinary HTTP(S) for unexpected paths.
$env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
Remove-Item Env:NO_PROXY -ErrorAction Ignore
Import-Module powershell-yaml -ErrorAction Stop
if ($Workers -eq 2 -and !(Get-Command Start-ThreadJob -CommandType Cmdlet -ErrorAction Ignore)) {
  throw 'Flat thread-job replay needs Start-ThreadJob on the module path.'
}
if (!(Get-Module PowerHTML -ListAvailable)) { throw 'Flat Prism replay needs PowerHTML already installed.' }

function Get-ReplayTaskYaml ([string]$TaskPath) {
  Get-ChildItem -LiteralPath $TaskPath -Filter '*.yaml' -File | ForEach-Object {
    [pscustomobject]@{ Name = $_.Name; Stamp = $_.LastWriteTimeUtc.Ticks; Hash = (Get-FileHash -LiteralPath $_.FullName).Hash }
  }
}

$runner = Join-Path $Repository 'Core/Index.ps1'
$plans = Get-Content -LiteralPath $Plan -Raw | ConvertFrom-Json -AsHashtable
$coordinator = [runspace]::DefaultRunspace.InstanceId.ToString()
foreach ($case in $plans) {
  foreach ($variant in 'Frozen', 'Provider') {
    $project = Join-Path $ModeRoot $case.id $variant
    $task = (New-Item -ItemType Directory -Path (Join-Path $project 'Tasks/qyzhg.Prism') -Force).FullName
    $refPath = Join-Path (Split-Path $Plan) 'reference'
    $rows = @(
      [ordered]@{ name = 'Host.StatusReport' }
      [ordered]@{ name = 'Messaging.Core' }
      [ordered]@{ name = 'Source.Core' }
      [ordered]@{ name = 'Source.GitHubRelease' }
      [ordered]@{ id = 'Content.Html'; name = 'Content.Html' }
      [ordered]@{ name = 'Content.Format' }
      [ordered]@{ id = 'offline-reference-repo'; name = 'WinGet.Repository.Local'; config = [ordered]@{ Path = $refPath; ManifestPath = 'manifests' } }
      [ordered]@{ id = 'offline-pub'; name = 'WinGet.Publication'; config = [ordered]@{ Mode = 'Commit'; Branch = 'master' }; bind = [ordered]@{ read = 'offline-reference-repo'; write = 'Content.Html' } }
      [ordered]@{ id = 'Task.Package'; name = 'Task.Package'; bind = [ordered]@{ publish = @('offline-pub') } }
    )
    $preset = & (Join-Path $Repository 'Utilities/Testing/New-DumplingsTestPreset.ps1') -Path "$project/Runner.yaml" -Store @{ stage = $Stage } -Row $rows
    Copy-Item -LiteralPath (Join-Path (Split-Path $Plan) 'release-input.json') -Destination $project
    $legacyTrap = (New-Item -ItemType Directory -Path (Join-Path $project 'Modules/Forbidden') -Force).FullName
    Set-Content -LiteralPath (Join-Path $legacyTrap 'Index.ps1') -Value "throw 'A flat Prism worker entered the legacy module loader.'"

    $scriptSource = Join-Path (Split-Path $Plan) 'scripts' $variant
    if ($variant -eq 'Frozen') {
      Copy-Item -LiteralPath (Join-Path $scriptSource 'Script.ps1') -Destination (Join-Path $task 'Frozen.ps1')
      Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'FrozenEntry.ps1') -Destination (Join-Path $task 'Script.ps1')
    } else { Copy-Item -LiteralPath (Join-Path $scriptSource 'Script.ps1') -Destination $task }
    $config = Get-Content -LiteralPath (Join-Path $scriptSource 'Config.yaml') -Raw | ConvertFrom-Yaml -Ordered
    $config['CheckVersionOnly'] = [bool]$case.checkVersionOnly
    $config | ConvertTo-Yaml -OutFile (Join-Path $task 'Config.yaml')
    if ($case.last) {
      [ordered]@{
        StateFormat = 2
        State       = [ordered]@{ Version = $case.last.version; Installer = @($case.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() }
      } | ConvertTo-Yaml -OutFile (Join-Path $task 'Log_1.yaml')
    }
    $beforeYaml = @(Get-ReplayTaskYaml $task)
    [ordered]@{
      # Legacy state writing predates the v2 Dry gate. Both replay variants must leave state untouched.
      Dry = $true; EnableWrite = ($variant -eq 'Provider'); EnableMessage = $true; EnableSubmit = $true
      Force = [bool]$case.force; SkipInstallerAnalysis = $true; Timeout = 90
      LocalRepoPath = Join-Path (Split-Path $Plan) 'reference'; WinGetOriginRepoOwner = 'offline'
      PrismVariant = $variant; PrismRepository = $Repository; PrismStageModules = Join-Path $Stage 'Plugins'
    } | ConvertTo-Yaml -OutFile (Join-Path $project 'Preference.yaml')

    $runnerLog = Join-Path $project 'runner.log'
    Push-Location -LiteralPath $project
    try {
      $results = @(& $runner -PresetPath $preset -Path (Join-Path $project 'Tasks') -Name 'qyzhg.Prism' -ThrottleLimit $Workers -PassThru 2>&1 3>&1 4>&1 5>&1 6>&1)
      $results | Out-File -LiteralPath $runnerLog
      $tasks = @($results | Where-Object { $_.PSObject.Properties['InvocationSucceeded'] })
      if ($tasks.Count -ne 1 -or !$tasks[0].InvocationSucceeded -or $tasks[0].Name -cne 'qyzhg.Prism') {
        throw "Core did not return one successful Prism task. See $runnerLog"
      }
    } finally { Pop-Location }
    $afterYaml = @(Get-ReplayTaskYaml $task)
    if (Compare-Object $beforeYaml $afterYaml -Property Name, Stamp, Hash -CaseSensitive) {
      throw "Dry replay changed task YAML: $project"
    }

    $proofs = @(Get-ChildItem -LiteralPath $project -Filter 'DumplingsWok*.json' | ForEach-Object {
        Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
      })
    $invocation = Get-Content -LiteralPath (Join-Path $project 'invocation.json') -Raw | ConvertFrom-Json
    $worker = @($proofs | Where-Object worker -CEQ $invocation.worker)
    if ($proofs.Count -ne $Workers -or $worker.Count -ne 1 -or $worker[0].runspace -cne $invocation.runspace -or
      @($proofs | Where-Object pid -NE $PID).Count -or
      @($proofs.runspace | Sort-Object -Unique).Count -ne $Workers -or
      (($coordinator -in $proofs.runspace) -ne ($Workers -eq 1))) {
      throw "Expected $Workers worker runspace(s) in the Core host process: $project"
    }
    $report = Get-Content -LiteralPath (Join-Path $project 'Outputs/Status/status.json') -Raw | ConvertFrom-Json
    if ($report.stopReason -cne 'Completed' -or $report.summary.succeeded -ne 1) {
      throw "Core status report did not record a successful run: $project"
    }
    Write-Output "$Workers worker(s) / $variant / $($case.id): $project"
  }
}
