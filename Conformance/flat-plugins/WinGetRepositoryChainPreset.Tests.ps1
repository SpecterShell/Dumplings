#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Root Preset.yaml local-first repository chain, dispatch arguments, and status history CLI' -Tag Unit, Offline {
  BeforeAll {
    $Script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Script:MergeScript = Join-Path $Script:RepoRoot 'Utilities/GitHubActions/Merge-AutomationStatusHistory.ps1'
    $Script:DispatchScript = Join-Path $Script:RepoRoot 'Utilities/GitHubActions/Invoke-DispatchedTasks.ps1'
    $Script:Utf8NoBom = [Text.UTF8Encoding]::new($false)

    function New-ZipWithStatusJson {
      param ([Parameter(Mandatory)][string]$JsonText)
      $Ms = [IO.MemoryStream]::new()
      try {
        $Archive = [IO.Compression.ZipArchive]::new($Ms, [IO.Compression.ZipArchiveMode]::Create, $true)
        try {
          $Entry = $Archive.CreateEntry('status.json')
          $Writer = [IO.StreamWriter]::new($Entry.Open(), $Script:Utf8NoBom)
          try { $Writer.Write($JsonText) } finally { $Writer.Dispose() }
        } finally { $Archive.Dispose() }
        return ,[byte[]]$Ms.ToArray()
      } finally { $Ms.Dispose() }
    }

    function Start-LoopbackMockServer {
      param ([Parameter(Mandatory)][hashtable]$Routes)
      $Tcp = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
      $Tcp.Start()
      $Port = ([Net.IPEndPoint]$Tcp.LocalEndpoint).Port
      $Tcp.Stop()

      $Prefix = "http://127.0.0.1:${Port}/"
      $Listener = [Net.HttpListener]::new()
      $Listener.Prefixes.Add($Prefix)
      $Listener.Start()

      $ServerJob = Start-ThreadJob -ScriptBlock {
        param ($HttpListener, $RouteTable)
        while ($HttpListener.IsListening) {
          try {
            $Ctx = $HttpListener.GetContext()
          } catch {
            break
          }
          try {
            $Path = $Ctx.Request.RawUrl
            $Resp = $Ctx.Response
            $Hit = if ($RouteTable.ContainsKey($Path)) { $RouteTable[$Path] } else { $null }
            if ($null -eq $Hit) {
              $Resp.StatusCode = 404
              $Resp.Close()
              continue
            }
            $Resp.StatusCode = [int]$Hit.StatusCode
            if ($Hit.ContainsKey('Location') -and $Hit.Location) {
              $Resp.Headers['Location'] = [string]$Hit.Location
            }
            if ($Hit.ContainsKey('ContentType') -and $Hit.ContentType) {
              $Resp.ContentType = [string]$Hit.ContentType
            }
            if ($Hit.ContainsKey('Bytes') -and $null -ne $Hit.Bytes) {
              $Bytes = [byte[]]$Hit.Bytes
              $Resp.ContentLength64 = $Bytes.LongLength
              $Resp.OutputStream.Write($Bytes, 0, $Bytes.Length)
            }
            $Resp.Close()
          } catch { $null = $_ }
        }
      } -ArgumentList $Listener, $Routes

      return [pscustomobject]@{
        BaseUrl  = $Prefix.TrimEnd('/')
        Listener = $Listener
        Job      = $ServerJob
      }
    }

    function Stop-LoopbackMockServer {
      param ($Server)
      if ($null -eq $Server) { return }
      try { $Server.Listener.Stop() } catch { $null = $_ }
      try { $Server.Listener.Close() } catch { $null = $_ }
      try { $null = Wait-Job -Job $Server.Job -Timeout 3; Remove-Job -Job $Server.Job -Force -ErrorAction SilentlyContinue } catch { $null = $_ }
    }
  }

  It 'activates root Preset.yaml cleanly without GH_DUMPLINGS_TOKEN and resolves winget-read-chain' {
    $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
      param($Root, $EmptyCwd)
      $ErrorActionPreference = 'Stop'
      Set-Location -LiteralPath $EmptyCwd
      [Environment]::SetEnvironmentVariable('GH_DUMPLINGS_TOKEN', $null, 'Process')
      Import-Module powershell-yaml -ErrorAction Stop
      Import-Module (Join-Path $Root 'Core/Libraries/PluginStore.psm1') -ErrorAction Stop
      # 1. Validate full root Preset.yaml composition (includes core, parsers, gpl-parsers, winget-repository)
      $RootPlan = Get-DumplingsPluginLoadPlan -Path (Join-Path $Root 'Preset.yaml')
      if (-not ($RootPlan.Entries.Id -contains 'Host.StatusReport')) { throw 'Host.StatusReport not selected in Preset.yaml.' }
      if (-not ($RootPlan.Instances.Contains('winget-read-chain'))) { throw 'winget-read-chain not selected in Preset.yaml.' }
      if ($RootPlan.Instances['winget-read-chain'].Config['ListingMode'] -cne 'FirstFound') { throw 'winget-read-chain ListingMode is not FirstFound.' }
      if ($RootPlan.Instances['winget-github-token'].Config['AllowMissing'] -ne $true) { throw 'winget-github-token AllowMissing is not true.' }
      if ($RootPlan.Instances['winget-local-repo'].Config['StaleWarningDays'] -ne 7) { throw 'winget-local-repo StaleWarningDays is not 7.' }
      if (-not ($RootPlan.Instances.Contains('winget-origin-repo'))) { throw 'winget-origin-repo not selected in Preset.yaml.' }
      if ($RootPlan.Instances['winget-origin-repo'].Config['Owner'] -cne 'SpecterShell') { throw 'winget-origin-repo Owner is not SpecterShell.' }
      if ($RootPlan.Instances['winget-origin-repo'].Config['SyncUpstream'] -ne $true) { throw 'winget-origin-repo SyncUpstream is not true.' }
      # 2. Activate Presets/winget-repository.yaml + Host.StatusReport offline via exported store (avoids parser NuGet downloads)
      $Stage = Join-Path $EmptyCwd 'StageRepo'
      $null = Export-DumplingsPluginStore -StorePath @((Join-Path $Root 'Modules/Dumplings.Plugins/Plugins')) -Plugin @('Host.StatusReport', 'Credentials.Token', 'WinGet.Repository.Local', 'WinGet.Repository.GitHub', 'WinGet.Repository.ReadChain') -Destination $Stage
      $null = New-Item -Path (Join-Path $EmptyCwd 'Presets') -ItemType Directory -Force
      Copy-Item -LiteralPath (Join-Path $Root 'Presets/winget-repository.yaml') -Destination (Join-Path $EmptyCwd 'Presets/winget-repository.yaml') -Force
      $OfflinePreset = Join-Path $EmptyCwd 'offline-repo-preset.yaml'
      Set-Content -LiteralPath $OfflinePreset -Value @'
- id: builtin
  name: core:plugin-store
  config:
    path: StageRepo/Plugins
- name: core:include
  config:
    path: Presets/winget-repository.yaml
- id: Host.StatusReport
  name: Host.StatusReport
'@
      $Plan = Get-DumplingsPluginLoadPlan -Path $OfflinePreset
      $Loaded = . (Join-Path $Root 'Core/Libraries/Import-DumplingsPluginLoadPlan.ps1') -Plan $Plan -PassThru
      try {
        $Chain = $Loaded.Runtime.Registry.Resolve('winget.repository.read', 'winget-read-chain')
        if ($null -eq $Chain) { throw 'winget-read-chain did not resolve.' }
        $Cred = $Loaded.Runtime.Registry.Resolve('credential.token', 'winget-github-token')
        if ($null -ne $Cred.GetToken()) { throw 'Expected null token when GH_DUMPLINGS_TOKEN is unset.' }
        'PresetRuntimeOK'
      } finally {
        $Loaded.Runtime.Dispose()
      }
    } -args $Script:RepoRoot, $TestDrive 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'PresetRuntimeOK'
  }

  It 'validates opt-in Presets/winget-publication.yaml with Mode, BaseRef, and ForkBaseRef' {
    $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
      param($Root, $EmptyCwd)
      $ErrorActionPreference = 'Stop'
      Set-Location -LiteralPath $EmptyCwd
      [Environment]::SetEnvironmentVariable('GH_DUMPLINGS_TOKEN', $null, 'Process')
      Import-Module powershell-yaml -ErrorAction Stop
      Import-Module (Join-Path $Root 'Core/Libraries/PluginStore.psm1') -ErrorAction Stop
      # 1. Validate full Preset.yaml + Presets/winget-publication.yaml load plan
      $RootPubPlan = Get-DumplingsPluginLoadPlan -Path (Join-Path $Root 'Preset.yaml') -PatchPath (Join-Path $Root 'Presets/winget-publication.yaml')
      if (-not ($RootPubPlan.Instances.Contains('winget-publication'))) { throw 'winget-publication not selected in overlay plan.' }
      if (-not ($RootPubPlan.Instances.Contains('winget-upstream-repo'))) { throw 'winget-upstream-repo not selected in overlay plan.' }
      if ($RootPubPlan.Instances['winget-upstream-repo'].Config['Owner'] -cne 'microsoft') { throw 'winget-upstream-repo Owner is not microsoft.' }
      # 2. Activate offline with Presets/winget-repository.yaml + Presets/winget-publication.yaml
      $Stage = Join-Path $EmptyCwd 'StagePub'
      $null = Export-DumplingsPluginStore -StorePath @((Join-Path $Root 'Modules/Dumplings.Plugins/Plugins')) -Plugin @('Credentials.Token', 'WinGet.Repository.Local', 'WinGet.Repository.GitHub', 'WinGet.Repository.ReadChain', 'WinGet.Publication') -Destination $Stage
      $null = New-Item -Path (Join-Path $EmptyCwd 'Presets') -ItemType Directory -Force
      Copy-Item -LiteralPath (Join-Path $Root 'Presets/winget-repository.yaml') -Destination (Join-Path $EmptyCwd 'Presets/winget-repository.yaml') -Force
      $OfflinePreset = Join-Path $EmptyCwd 'offline-pub-preset.yaml'
      Set-Content -LiteralPath $OfflinePreset -Value @'
- id: builtin
  name: core:plugin-store
  config:
    path: StagePub/Plugins
- name: core:include
  config:
    path: Presets/winget-repository.yaml
'@
      $Plan = Get-DumplingsPluginLoadPlan -Path $OfflinePreset -PatchPath (Join-Path $Root 'Presets/winget-publication.yaml')
      $Loaded = . (Join-Path $Root 'Core/Libraries/Import-DumplingsPluginLoadPlan.ps1') -Plan $Plan -PassThru
      try {
        $Pub = $Loaded.Runtime.Registry.Resolve('winget.manifest.publication', 'winget-publication')
        if ($null -eq $Pub) { throw 'winget-publication did not resolve.' }
        'PublicationOverlayOK'
      } finally {
        $Loaded.Runtime.Dispose()
      }
    } -args $Script:RepoRoot, $TestDrive 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'PublicationOverlayOK'
  }

  It 'parses workflow_dispatch arguments cleanly without trailing colons and applies real Host.Preferences overrides' {
    $DefaultRes = & $Script:DispatchScript -RawParams '' -RepoRoot $Script:RepoRoot -ResolveOnly
    $DefaultRes.RunnerBound['ThrottleLimit'] | Should -Be 6
    $DefaultRes.PreferenceBound['EnableWrite'] | Should -BeTrue
    $DefaultRes.PreferenceBound['EnableMessage'] | Should -BeTrue
    $DefaultRes.PreferenceBound['EnableSubmit'] | Should -BeTrue

    $CustomRes = & $Script:DispatchScript -RawParams "-Name 'Alpha', 'Beta' -ThrottleLimit 4 -EnableWrite:`$false -EnableMessage `$false -Dry -Timeout 45 -PatchPath Presets/winget-publication.yaml" -RepoRoot $Script:RepoRoot -ResolveOnly
    $CustomRes.RunnerBound['Name'] | Should -Be @('Alpha', 'Beta')
    $CustomRes.RunnerBound['ThrottleLimit'] | Should -Be 4
    $CustomRes.RunnerBound['PatchPath'] | Should -Be @('Presets/winget-publication.yaml')
    $CustomRes.PreferenceBound['EnableWrite'] | Should -BeFalse
    $CustomRes.PreferenceBound['EnableMessage'] | Should -BeFalse
    $CustomRes.PreferenceBound['EnableSubmit'] | Should -BeTrue
    $CustomRes.PreferenceBound['Dry'] | Should -BeTrue
    $CustomRes.PreferenceBound['Timeout'] | Should -Be 45

    # Verify Host.Preferences runtime receives exact uncorrupted keys (no trailing colons)
    Import-Module (Join-Path $Script:RepoRoot 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    $PrefDef = & (Join-Path $Script:RepoRoot 'Modules/Dumplings.Plugins/Plugins/Host.Preferences/Runtime.ps1')
    $PrefDef.Id = 'Host.Preferences'
    $PrefDef.Config = @{ PreferencePath = 'NonExistentPref.yaml'; ApplyDefaultParameterValues = $false; InstallMissingModules = $false }
    $CoreHostDef = @{
      Id       = 'core.host.stub'
      Provides = @('core.host')
      Apply    = {
        param($Context)
        $Context.Provide('core.host', @{ RootPath = $TestDrive; Params = $CustomRes.Params })
      }
    }
    $Rt = Start-DumplingsPluginRuntime -Plugin @($CoreHostDef, $PrefDef)
    try {
      $Prefs = ($Rt.Registry.Resolve('host.preferences', 'Host.Preferences')).Preference
      $Prefs.Contains('EnableWrite:') | Should -BeFalse
      $Prefs['EnableWrite'] | Should -BeFalse
      $Prefs['EnableMessage'] | Should -BeFalse
      $Prefs['EnableSubmit'] | Should -BeTrue
      $Prefs['Dry'] | Should -BeTrue
      $Prefs['Timeout'] | Should -Be 45
    } finally {
      $Rt.Dispose()
    }

    # Reject invalid bools, redirections, and unapproved preset/patch paths
    { & $Script:DispatchScript -RawParams '-EnableWrite false' -RepoRoot $Script:RepoRoot -ResolveOnly } | Should -Throw '*boolean literal*'
    { & $Script:DispatchScript -RawParams '-Dry > evil.txt' -RepoRoot $Script:RepoRoot -ResolveOnly } | Should -Throw '*redirections*'
    { & $Script:DispatchScript -RawParams '-PresetPath Secret.yaml' -RepoRoot $Script:RepoRoot -ResolveOnly } | Should -Throw '*only permits*'
    { & $Script:DispatchScript -RawParams '-PatchPath ../outside.yaml' -RepoRoot $Script:RepoRoot -ResolveOnly } | Should -Throw "*without '..'*"
    { & $Script:DispatchScript -RawParams '-UnknownFlag' -RepoRoot $Script:RepoRoot -ResolveOnly } | Should -Throw '*Disallowed*'
  }

  It 'recovers trusted workflow artifacts and missing attempts via loopback API, rejects untrusted provenance, and applies preset limits' {
    $Work = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $CacheDir = Join-Path $Work 'cache'
    $OutDir = Join-Path $Work 'pages'
    $null = New-Item -Path (Join-Path $CacheDir 'runs') -ItemType Directory -Force

    $Now = [datetimeoffset]::Parse('2026-12-15T14:00:00Z')
    # Pre-seed 1 cached attempt (run 100 attempt 1) to exercise the 1-item cache path AND recover attempt 2 independently!
    $Run100A1 = [ordered]@{
      schemaVersion = 2; sanitized = $true; runKey = '2026-12-15T10-00-00Z_run-100-a1'
      generatedAt = '2026-12-15T10:00:00Z'; stopReason = 'Completed'
      run = @{ runId = '100'; runAttempt = '1'; repository = 'SpecterShell/Dumplings' }
      summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @(@{ name = 'Acme.A1'; state = 'Succeeded'; statuses = @(); logs = @() })
    }
    [IO.File]::WriteAllText((Join-Path $CacheDir 'runs/2026-12-15T10-00-00Z_run-100-a1.json'), ($Run100A1 | ConvertTo-Json -Depth 8 -Compress), $Script:Utf8NoBom)

    # Attempt 2 of run 100 (should be recovered from artifact!)
    $Run100A2Json = ([ordered]@{
        schemaVersion = 2; sanitized = $true; runKey = '2026-12-15T11-00-00Z_run-100-a2'
        generatedAt = '2026-12-15T11:00:00Z'; stopReason = 'Completed'
        run = @{ runId = '100'; runAttempt = '2'; repository = 'SpecterShell/Dumplings' }
        summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @(@{ name = 'Acme.A2'; state = 'Succeeded'; statuses = @(); logs = @() })
      } | ConvertTo-Json -Depth 8 -Compress)

    # Run 101 artifact with SPOOFED embedded runId (must be rejected!)
    $SpoofedJson = ([ordered]@{
        schemaVersion = 2; sanitized = $true; runKey = '2026-12-15T11-30-00Z_run-999-a1'
        generatedAt = '2026-12-15T11:30:00Z'; stopReason = 'Completed'
        run = @{ runId = '999'; runAttempt = '1'; repository = 'SpecterShell/Dumplings' }
        summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @()
      } | ConvertTo-Json -Depth 8 -Compress)

    # Run 104 artifact with FUTURE 2099 embedded timestamp (must be rejected!)
    $FutureArtJson = ([ordered]@{
        schemaVersion = 2; sanitized = $true; runKey = '2099-01-01T00-00-00Z_run-104-a1'
        generatedAt = '2099-01-01T00:00:00Z'; stopReason = 'Completed'
        run = @{ runId = '104'; runAttempt = '1'; repository = 'SpecterShell/Dumplings' }
        summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @()
      } | ConvertTo-Json -Depth 8 -Compress)

    # Current run 102
    $CurFile = Join-Path $Work 'current.json'
    [IO.File]::WriteAllText($CurFile, ([ordered]@{
          schemaVersion = 2; sanitized = $true; runKey = '2026-12-15T13-00-00Z_run-102-a1'
          generatedAt = '2026-12-15T13:00:00Z'; stopReason = 'Completed'
          run = @{ runId = '102'; runAttempt = '1'; repository = 'SpecterShell/Dumplings' }
          summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @(@{ name = 'Acme.Cur'; state = 'Succeeded'; statuses = @(); logs = @() })
        } | ConvertTo-Json -Depth 8 -Compress), $Script:Utf8NoBom)

    # Custom preset with core:include, inline comment, and flow-style patch override to test zero-dependency YAML fallback!
    $IncludedPreset = Join-Path $Work 'IncludedCore.yaml'
    [IO.File]::WriteAllText($IncludedPreset, "- id: Host.StatusReport`n  name: Host.StatusReport`n", $Script:Utf8NoBom)
    $CustomPreset = Join-Path $Work 'CustomPreset.yaml'
    [IO.File]::WriteAllText($CustomPreset, "- name: core:include`n  config:`n    path: IncludedCore.yaml`n- id: Host.StatusReport`n  config:`n    HistoryFullRuns: 3 # hours`n    HistoryCompactRuns: 10 # total`n", $Script:Utf8NoBom)
    $FlowPatch = Join-Path $Work 'FlowPatch.yaml'
    [IO.File]::WriteAllText($FlowPatch, "- { id: Host.StatusReport, config: { HistoryFullRuns: 1, OutputSubdirectory: CustomStatus } }`n", $Script:Utf8NoBom)
    $ResolvedSubdir = & $Script:MergeScript -PresetPath $CustomPreset -PatchPath @($FlowPatch) -PrintOutputSubdirectory -UseYamlFallback
    $ResolvedSubdir | Should -BeExactly 'CustomStatus'

    $ZipA2 = New-ZipWithStatusJson -JsonText $Run100A2Json
    $ZipSpoof = New-ZipWithStatusJson -JsonText $SpoofedJson
    $ZipFuture = New-ZipWithStatusJson -JsonText $FutureArtJson

    $Routes = @{
      '/repos/SpecterShell/Dumplings/actions/runs/102' = @{
        StatusCode = 200; ContentType = 'application/json'
        Bytes      = $Script:Utf8NoBom.GetBytes((@{ id = 102; workflow_id = 777; repository = @{ id = 42 } } | ConvertTo-Json -Compress))
      }
      '/repos/SpecterShell/Dumplings/actions/workflows/777/runs?per_page=100&page=1&branch=main' = @{
        StatusCode = 200; ContentType = 'application/json'
        Bytes      = $Script:Utf8NoBom.GetBytes((@{
              workflow_runs = @(
                @{ id = 100; workflow_id = 777; run_attempt = 2; head_branch = 'main'; created_at = '2026-12-15T10:00:00Z'; repository = @{ id = 42 }; head_repository = @{ id = 42 } }
                @{ id = 101; workflow_id = 777; run_attempt = 1; head_branch = 'main'; created_at = '2026-12-15T11:30:00Z'; repository = @{ id = 42 }; head_repository = @{ id = 42 } }
                @{ id = 103; workflow_id = 777; run_attempt = 1; head_branch = 'main'; created_at = '2026-12-15T11:45:00Z'; repository = @{ id = 42 }; head_repository = @{ id = 9999 } }
                @{ id = 104; workflow_id = 777; run_attempt = 1; head_branch = 'main'; created_at = '2026-12-15T11:55:00Z'; repository = @{ id = 42 }; head_repository = @{ id = 42 } }
                @{ id = 105; workflow_id = 777; run_attempt = 1; head_branch = 'main'; created_at = '2026-12-15T11:56:00Z'; repository = @{ id = 42 }; head_repository = @{ id = 42 } }
              )
            } | ConvertTo-Json -Depth 6 -Compress))
      }
      '/repos/SpecterShell/Dumplings/actions/workflows/777/runs?per_page=100&page=2&branch=main' = @{
        StatusCode = 200; ContentType = 'application/json'
        Bytes      = $Script:Utf8NoBom.GetBytes('{"workflow_runs":[]}')
      }
      '/repos/SpecterShell/Dumplings/actions/artifacts?name=status-page&per_page=100&page=1' = @{
        StatusCode = 200; ContentType = 'application/json'
        Bytes      = $Script:Utf8NoBom.GetBytes('')
      }
      '/repos/SpecterShell/Dumplings/actions/artifacts?name=status-page&per_page=100&page=2' = @{
        StatusCode = 200; ContentType = 'application/json'
        Bytes      = $Script:Utf8NoBom.GetBytes('{"artifacts":[]}')
      }
      '/zip/a2'        = @{ StatusCode = 200; ContentType = 'application/zip'; Bytes = $ZipA2 }
      '/zip/spoof'     = @{ StatusCode = 200; ContentType = 'application/zip'; Bytes = $ZipSpoof }
      '/zip/future'    = @{ StatusCode = 200; ContentType = 'application/zip'; Bytes = $ZipFuture }
      '/zip/signederr' = @{ StatusCode = 302; Location = '/blob/fail?sv=2025&sig=secretSignedQueryValue999' }
      '/blob/fail?sv=2025&sig=secretSignedQueryValue999' = @{ StatusCode = 500; ContentType = 'text/plain'; Bytes = $Script:Utf8NoBom.GetBytes('boom') }
      '/pages/history/index.json' = @{ StatusCode = 404 }
    }

    $Server = Start-LoopbackMockServer -Routes $Routes
    try {
      $Routes['/repos/SpecterShell/Dumplings/actions/artifacts?name=status-page&per_page=100&page=1'].Bytes = $Script:Utf8NoBom.GetBytes((@{
            artifacts = @(
              @{ id = 1; expired = $false; created_at = '2026-12-15T11:00:00Z'; archive_download_url = "$($Server.BaseUrl)/zip/a2"; workflow_run = @{ id = 100; repository_id = 42; head_repository_id = 42; head_branch = 'main' } }
              @{ id = 2; expired = $false; created_at = '2026-12-15T11:30:00Z'; archive_download_url = "$($Server.BaseUrl)/zip/spoof"; workflow_run = @{ id = 101; repository_id = 42; head_repository_id = 42; head_branch = 'main' } }
              @{ id = 3; expired = $false; created_at = '2026-12-15T11:45:00Z'; archive_download_url = "$($Server.BaseUrl)/zip/a2"; workflow_run = @{ id = 103; repository_id = 42; head_repository_id = 9999; head_branch = 'main' } }
              @{ id = 4; expired = $false; created_at = '2026-12-15T11:50:00Z'; archive_download_url = "$($Server.BaseUrl)/zip/a2"; workflow_run = @{ id = 888; repository_id = 42; head_repository_id = 42; head_branch = 'main' } }
              @{ id = 5; expired = $false; created_at = '2026-12-15T11:55:00Z'; archive_download_url = "$($Server.BaseUrl)/zip/future"; workflow_run = @{ id = 104; repository_id = 42; head_repository_id = 42; head_branch = 'main' } }
              @{ id = 6; expired = $false; created_at = '2026-12-15T11:56:00Z'; archive_download_url = "$($Server.BaseUrl)/zip/signederr"; workflow_run = @{ id = 105; repository_id = 42; head_repository_id = 42; head_branch = 'main' } }
            )
          } | ConvertTo-Json -Depth 6 -Compress))

      $Warnings = @()
      & $Script:MergeScript `
        -CurrentStatusFile $CurFile `
        -HistoryCacheDirectory $CacheDir `
        -OutputDirectory $OutDir `
        -Repository 'SpecterShell/Dumplings' `
        -WorkflowName 'Automation' `
        -CurrentRunId '102' `
        -Branch 'main' `
        -LivePagesBaseUrl "$($Server.BaseUrl)/pages" `
        -GitHubToken 'synthetic-test-token' `
        -GitHubApiBaseUrl $Server.BaseUrl `
        -PresetPath $CustomPreset `
        -PatchPath @($FlowPatch) `
        -NowUtc $Now `
        -UseYamlFallback `
        -AllowLoopbackHttp `
        -WarningVariable Warnings

      ($Warnings -join "`n") | Should -Not -Match 'secretSignedQueryValue999'

      $Index = Get-Content -LiteralPath (Join-Path $OutDir 'history/index.json') -Raw | ConvertFrom-Json -DateKind String
      $Index.retention.maxFullRuns | Should -Be 1
      $Index.runCount | Should -Be 3
      @($Index.runs.runKey) | Should -Contain '2026-12-15T13-00-00Z_run-102-a1'
      @($Index.runs.runKey) | Should -Contain '2026-12-15T11-00-00Z_run-100-a2'
      @($Index.runs.runKey) | Should -Contain '2026-12-15T10-00-00Z_run-100-a1'
      @($Index.runs.runKey) | Should -Not -Contain '2026-12-15T11-30-00Z_run-999-a1'
      @($Index.runs.runKey) | Should -Not -Contain '2099-01-01T00-00-00Z_run-104-a1'
    } finally {
      Stop-LoopbackMockServer -Server $Server
    }
  }

  It 'recovers live Pages snapshots with SHA-256 verification and aborts safely on recovery failure or unreachable live Pages' {
    $Work = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $Work -ItemType Directory -Force
    $Now = [datetimeoffset]::Parse('2026-12-15T14:00:00Z')

    $PriorKey = '2026-12-15T12-00-00Z_run-200-a1'
    $PriorJson = ([ordered]@{
        schemaVersion = 2; sanitized = $true; runKey = $PriorKey
        generatedAt = '2026-12-15T12:00:00Z'; stopReason = 'Completed'
        run = @{ runId = '200'; runAttempt = '1'; repository = 'SpecterShell/Dumplings' }
        summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @(@{ name = 'Acme.Live'; state = 'Succeeded'; statuses = @(); logs = @() })
      } | ConvertTo-Json -Depth 8 -Compress)
    $PriorBytes = $Script:Utf8NoBom.GetBytes($PriorJson)
    $PriorSha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($PriorBytes)).ToLowerInvariant()

    $CurFile = Join-Path $Work 'cur.json'
    [IO.File]::WriteAllText($CurFile, ([ordered]@{
          schemaVersion = 2; sanitized = $true; runKey = '2026-12-15T13-00-00Z_run-201-a1'
          generatedAt = '2026-12-15T13:00:00Z'; stopReason = 'Completed'
          run = @{ runId = '201'; runAttempt = '1'; repository = 'SpecterShell/Dumplings' }
          summary = @{ total = 1; succeeded = 1; failed = 0 }; tasks = @(@{ name = 'Acme.Cur'; state = 'Succeeded'; statuses = @(); logs = @() })
        } | ConvertTo-Json -Depth 8 -Compress), $Script:Utf8NoBom)

    $LiveIndexGood = (@{
        schemaVersion = 2; runCount = 1
        runs = @(@{ runKey = $PriorKey; generatedAt = '2026-12-15T12:00:00Z'; sha256 = $PriorSha; run = @{ runId = '200'; runAttempt = '1' } })
      } | ConvertTo-Json -Depth 6 -Compress)
    $LiveIndexBadHash = (@{
        schemaVersion = 2; runCount = 1
        runs = @(@{ runKey = $PriorKey; generatedAt = '2026-12-15T12:00:00Z'; sha256 = ('0' * 64); run = @{ runId = '200'; runAttempt = '1' } })
      } | ConvertTo-Json -Depth 6 -Compress)

    $Routes = @{
      '/ok/history/index.json'                      = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $Script:Utf8NoBom.GetBytes($LiveIndexGood) }
      "/ok/history/runs/${PriorKey}.json"           = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $PriorBytes }
      '/badhash/history/index.json'                 = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $Script:Utf8NoBom.GetBytes($LiveIndexBadHash) }
      "/badhash/history/runs/${PriorKey}.json"      = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $PriorBytes }
      '/down/history/index.json'                    = @{ StatusCode = 503; ContentType = 'text/plain'; Bytes = $Script:Utf8NoBom.GetBytes('unavailable') }
      '/malformed-null/history/index.json'          = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $Script:Utf8NoBom.GetBytes('{"runs":null}') }
      '/malformed-str/history/index.json'           = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $Script:Utf8NoBom.GetBytes('{"runs":"broken"}') }
      '/malformed-empty/history/index.json'         = @{ StatusCode = 200; ContentType = 'application/json'; Bytes = $Script:Utf8NoBom.GetBytes('{"runs":[]}') }
      '/firstdeploy/history/index.json'             = @{ StatusCode = 404 }
    }

    $Server = Start-LoopbackMockServer -Routes $Routes
    try {
      # 1. Cache containing structurally invalid task entries ([null] OR non-string name/state types) must NOT suppress live Pages recovery!
      $CacheOk = Join-Path $Work 'cache-ok'
      $null = New-Item -Path (Join-Path $CacheOk 'runs') -ItemType Directory -Force
      $BadCachedSameKey = '{"schemaVersion":2,"sanitized":true,"runKey":"2026-12-15T12-00-00Z_run-200-a1","generatedAt":"2026-12-15T12:00:00Z","summary":{"total":1,"failed":1},"tasks":[{"name":{},"state":false}]}'
      [IO.File]::WriteAllText((Join-Path $CacheOk "runs/${PriorKey}.json"), $BadCachedSameKey, $Script:Utf8NoBom)
      $BadCachedArrayState = '{"schemaVersion":2,"sanitized":true,"runKey":"2026-12-15T11-00-00Z_run-198-a1","generatedAt":"2026-12-15T11:00:00Z","summary":{"total":1,"failed":1},"tasks":[{"name":"Foo","state":["Failed"]}]}'
      [IO.File]::WriteAllText((Join-Path $CacheOk 'runs/2026-12-15T11-00-00Z_run-198-a1.json'), $BadCachedArrayState, $Script:Utf8NoBom)
      $OutOk = Join-Path $Work 'out-ok'
      & $Script:MergeScript -CurrentStatusFile $CurFile -HistoryCacheDirectory $CacheOk -OutputDirectory $OutOk -LivePagesBaseUrl "$($Server.BaseUrl)/ok" -SkipArtifactRecovery -NowUtc $Now -AllowLoopbackHttp
      $IdxOk = Get-Content -LiteralPath (Join-Path $OutOk 'history/index.json') -Raw | ConvertFrom-Json -DateKind String
      $IdxOk.runCount | Should -Be 2
      $RecoveredPrior = Get-Content -LiteralPath (Join-Path $OutOk "history/runs/${PriorKey}.json") -Raw | ConvertFrom-Json -DateKind String
      $RecoveredPrior.tasks.Count | Should -Be 1
      $RecoveredPrior.tasks[0].name | Should -BeExactly 'Acme.Live'

      # 2. Corrupt cache + singleton array "[{}]" + SHA-256 mismatch on live recovery -> MUST abort without writing OutputDirectory
      $CacheCorrupt = Join-Path $Work 'cache-corrupt'
      $null = New-Item -Path (Join-Path $CacheCorrupt 'runs') -ItemType Directory -Force
      [IO.File]::WriteAllText((Join-Path $CacheCorrupt 'runs/2026-12-15T11-00-00Z_run-199-a1.json'), '{not-json', $Script:Utf8NoBom)
      [IO.File]::WriteAllText((Join-Path $CacheCorrupt 'runs/2026-12-15T11-05-00Z_run-198-a1.json'), '[{}]', $Script:Utf8NoBom)
      $OutAbort1 = Join-Path $Work 'out-abort1'
      { & $Script:MergeScript -CurrentStatusFile $CurFile -HistoryCacheDirectory $CacheCorrupt -OutputDirectory $OutAbort1 -LivePagesBaseUrl "$($Server.BaseUrl)/badhash" -SkipArtifactRecovery -NowUtc $Now -AllowLoopbackHttp } | Should -Throw '*Aborting deployment*'
      Test-Path -LiteralPath $OutAbort1 | Should -BeFalse

      # 3. Live Pages 503 error + malformed live indexes (null, string, empty array) -> MUST abort
      foreach ($BadPath in 'down', 'malformed-null', 'malformed-str', 'malformed-empty') {
        $CacheBad = Join-Path $Work "cache-$BadPath"
        $OutBad = Join-Path $Work "out-$BadPath"
        { & $Script:MergeScript -CurrentStatusFile $CurFile -HistoryCacheDirectory $CacheBad -OutputDirectory $OutBad -LivePagesBaseUrl "$($Server.BaseUrl)/$BadPath" -SkipArtifactRecovery -NowUtc $Now -AllowLoopbackHttp } | Should -Throw '*cannot confirm first deployment*'
        Test-Path -LiteralPath $OutBad | Should -BeFalse
      }

      # 4. Valid MaxFullRuns=1, MaxCompactRuns=1 succeeds even when live Pages reports prior runs
      $CacheSingle = Join-Path $Work 'cache-single'
      $OutSingle = Join-Path $Work 'out-single'
      & $Script:MergeScript -CurrentStatusFile $CurFile -HistoryCacheDirectory $CacheSingle -OutputDirectory $OutSingle -LivePagesBaseUrl "$($Server.BaseUrl)/ok" -MaxFullRuns 1 -MaxCompactRuns 1 -SkipArtifactRecovery -NowUtc $Now -AllowLoopbackHttp
      $IdxSingle = Get-Content -LiteralPath (Join-Path $OutSingle 'history/index.json') -Raw | ConvertFrom-Json -DateKind String
      $IdxSingle.runCount | Should -Be 1

      # 5. Confirmed 404 first deploy + empty cache -> succeeds
      $CacheFirst = Join-Path $Work 'cache-first'
      $OutFirst = Join-Path $Work 'out-first'
      & $Script:MergeScript -CurrentStatusFile $CurFile -HistoryCacheDirectory $CacheFirst -OutputDirectory $OutFirst -LivePagesBaseUrl "$($Server.BaseUrl)/firstdeploy" -SkipArtifactRecovery -NowUtc $Now -AllowLoopbackHttp
      Test-Path -LiteralPath (Join-Path $OutFirst 'status.json') -PathType Leaf | Should -BeTrue
    } finally {
      Stop-LoopbackMockServer -Server $Server
    }
  }
}
