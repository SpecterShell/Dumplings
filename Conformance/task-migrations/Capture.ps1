#Requires -Version 7.6
param(
  [Parameter(Mandatory)][string]$RunPath,
  [bool]$PrismOnly,
  [bool]$UseTaskProvider,
  [string]$StagedEvidenceRoot,
  [string]$StageRoot
)

BeforeDiscovery {
  $kinds = if ($PrismOnly) { 'ordinary' } else { 'ordinary', 'tracked' }
  $cases = foreach ($kind in $kinds) {
    $fixture = Get-Content "$PSScriptRoot/../task-decisions/$kind.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    foreach ($case in $fixture.cases) { @{ fixture = $fixture; case = $case; kind = $kind } }
  }
}
Describe 'Actual task scripts in dry submission mode' {
  BeforeAll {
    if ($UseTaskProvider -and -not $StagedEvidenceRoot) {
      $previousGitHubToken = [Environment]::GetEnvironmentVariable('GH_DUMPLINGS_TOKEN')
      $env:GH_DUMPLINGS_TOKEN = ' '
    }
    $root = (Resolve-Path "$PSScriptRoot/../..").Path
    if ($UseTaskProvider) {
      Import-Module "$root/Core/Libraries/Framework.psm1", "$root/Core/Libraries/PluginRuntime.psm1", "$root/Core/Libraries/TaskProviders.psm1" -ErrorAction Stop
      Import-Module "$root/Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1" -ErrorAction Stop
      Initialize-DumplingsTaskProviders
      $runScope = [Dumplings.Core.ResourceScope]::new('task migration replay')
    }
    $pluginLoad = . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Source.GitHubRelease -PassThru
    if (!$UseTaskProvider) {
      . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    }
    if ($PrismOnly -or $UseTaskProvider) {
      $prismConfig = Get-Content -LiteralPath "$RunPath/scripts/qyzhg.Prism/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    }
    if ($StagedEvidenceRoot) {
      . "$PSScriptRoot/prism-source/ReleaseObservation.ps1"
      $releaseFixturePath = "$RunPath/release-input.json"
      $releaseFixture = (Get-Content "$PSScriptRoot/../task-decisions/ordinary.v1.json" -Raw | ConvertFrom-Json).release
      $releaseFixture.body = 'Fixed **offline** replay.'
      $releaseFixture | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $releaseFixturePath
    }
    if ($UseTaskProvider) {
      $prismConfig.Source.Provider | Should -BeExactly 'github-release'
      $prismConfig.Source.Options.Repository | Should -BeExactly 'qyzhg/prism'
      if (-not $StagedEvidenceRoot) {
        $registry = [Dumplings.Core.ProviderRegistry]::new()
        $runScope.Own($registry)
        Invoke-DumplingsPluginHook -Runtime $pluginLoad.Runtime -Name 'providers:register' -Context @{ Registry = $registry; Scope = $runScope }
        $registry.Seal()
        $prismBinding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'qyzhg.Prism' -Source $prismConfig.Source
        $client = Import-Module -Name $prismBinding.Services['github-api'] -Scope Local -PassThru -ErrorAction Stop
        $boundCommand = $client.ExportedFunctions['Invoke-GitHubApi']
        $originalClient = $boundCommand.ScriptBlock
        $expectedReader = [IO.Path]::GetFullPath($prismBinding.ScriptPath)
        $fixtureClient = {
          [CmdletBinding()]
          param ([uri]$Uri)
          if ($Uri.AbsoluteUri -cne 'https://api.github.com/repos/qyzhg/prism/releases/latest') {
            throw "Unexpected offline GitHub URI: $Uri"
          }
          $callers = @(Get-PSCallStack | Where-Object ScriptName | ForEach-Object { [IO.Path]::GetFullPath($_.ScriptName) })
          if ($expectedReader -cnotin $callers -or $null -eq $global:ReplayPrismRelease) {
            throw 'Expected a fixture request from the bound GitHub release reader.'
          }
          $global:ReplayEvents.Add('Release')
          $global:ReplayPrismRelease
        }.GetNewClosure()
        & $boundCommand.Module {
          param ([scriptblock]$Implementation)
          Set-Item -Path Function:script:Invoke-GitHubApi -Value $Implementation
        } $fixtureClient
      }
    }
    function Invoke-Script($this) { & $this.ScriptPath }
    function global:Write-Log {
      param([Parameter(ValueFromPipeline)]$Object, $Level)
      process {
        if ($Object -like 'Writing current state to log file *') { $global:ReplayEvents.Add('Write') }
        if ($Object -ceq 'Submitting WinGet manifests') { $global:ReplayEvents.Add('Submit') }
        if ($Object -ceq 'Running in dry mode. Exiting...') { $global:ReplayEvents.Add('DryReturn') }
      }
    }
    function global:Show-Markdown {
      param([Parameter(ValueFromPipeline)]$InputObject)
      process { $global:ReplayEvents.Add('Print'); $global:ReplayPrinted.Add($InputObject) }
    }
    function Add-QueueRecord {
      param($Message, [switch]$AsMarkdown, $QueueKey, $SessionKey)
      $events.Add('Queue')
      $messages.Add([ordered]@{ text = $Message; markdown = [bool]$AsMarkdown; queue = $QueueKey; session = $SessionKey })
      @{ State = 'Queued' }
    }
    function global:Invoke-GitHubApi($Uri) {
      if ($global:ReplayUsesPrismBinding) { throw 'Prism must request the release through its configured source provider.' }
      $Uri | Should -BeExactly 'https://api.github.com/repos/qyzhg/prism/releases/latest'
      $global:ReplayEvents.Add('Release')
      $global:ReplayPrismRelease
    }
    function global:Read-ProductVersionFromExe($Path) {
      $global:ReplayEvents.Add('ReadVersion')
      [IO.File]::ReadAllText($Path).Split(':')[0]
    }
  }

  AfterAll {
    if ($UseTaskProvider -and -not $StagedEvidenceRoot) {
      if ($originalClient) {
        & $boundCommand.Module {
          param ([scriptblock]$Implementation)
          Set-Item -Path Function:script:Invoke-GitHubApi -Value $Implementation
        } $originalClient
      }
      [Environment]::SetEnvironmentVariable('GH_DUMPLINGS_TOKEN', $previousGitHubToken)
    }
    if ($runScope) {
      $runScope.Dispose()
      Clear-DumplingsTaskProviders
      & (Get-Module TaskProviders) { Remove-Variable WinGetUserAgent -Scope Script -ErrorAction Ignore }
    }
  }

  if ($UseTaskProvider -and -not $StagedEvidenceRoot) {
    It 'passes through the original GitHub release object' -ForEach @{ release = $cases[0].fixture.release } {
      $global:ReplayEvents = $events = [Collections.Generic.List[string]]::new()
      $global:ReplayPrismRelease = $release
      $scope = $runScope.CreateChild('release identity')
      try {
        $actual = @(Invoke-DumplingsTaskSource -Binding $prismBinding -Scope $scope)
        $actual.Count | Should -Be 1
        [object]::ReferenceEquals($actual[0], $release) | Should -BeTrue
        $events.ToArray() | Should -Be @('Release')
      } finally { $scope.Dispose() }
    }
  }

  It '<fixture.task>/<case.id>' -ForEach $cases {
    $name = $fixture.task
    $global:ReplayUsesPrismBinding = $usePrismBinding = $UseTaskProvider -and $name -ceq 'qyzhg.Prism'
    $dir = (New-Item -ItemType Directory "$RunPath/$name/$($case.id)").FullName
    $work = (New-Item -ItemType Directory "$dir/task").FullName
    Copy-Item "$RunPath/scripts/$name/Script.ps1" $work
    $Global:DumplingsOutput = $dir
    $Global:DumplingsCache = $work
    $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
    $Global:DumplingsPreference = @{
      Dry = $true; EnableWrite = $true; EnableMessage = $true; EnableSubmit = $true
      Force = [bool]$case.force; SkipInstallerAnalysis = $true
      LocalRepoPath = "$PSScriptRoot/reference"; WinGetOriginRepoOwner = 'offline'
    }
    $global:ReplayEvents = $events = [Collections.Generic.List[string]]::new()
    $global:ReplayPrinted = $printed = [Collections.Generic.List[string]]::new()
    $messages = [Collections.Generic.List[object]]::new()
    $WinGetUserAgent = $fixture.userAgent
    if ($UseTaskProvider -and $kind -eq 'tracked') {
      # Provider scripts run in Core's module rather than the Pester caller's scope.
      & (Get-Module TaskProviders) { param ($Value) $script:WinGetUserAgent = $Value } $fixture.userAgent
    }
    $abc = 'https://perbank.cdn-static.abchina.com/POBNew/ext/PowerExtensionABC.exe'
    if ($kind -eq 'ordinary') {
      # Exercise real Markdown extraction, including its locale ordering.
      $release = Copy-Object $fixture.release
      $release.body = 'Fixed **offline** replay.'
      if ($StagedEvidenceRoot) {
        $release = Get-Content -LiteralPath $releaseFixturePath -Raw | ConvertFrom-Json
      }
      $prior = if ($case.last) { [ordered]@{ Version = $case.last.version; Installer = @($case.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() } }
    } else { $prior = if ($case.last) { $fixture[$case.last] } }
    $global:ReplayPrismRelease = if ($kind -eq 'ordinary' -and (!$StagedEvidenceRoot -or !$usePrismBinding)) { $release }
    $seededLogs = 0
    if ($prior) {
      if ($UseTaskProvider) {
        $v2Prior = Copy-Object $prior
        if ($case.last -eq 'legacy' -and -not $v2Prior.Contains('InstallerTracking')) {
          $v2Prior.Remove('ETag')
          $inst0 = $v2Prior.Installer[0]
          $autoKey = 'auto:' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes('{}')))
          $v2Prior['InstallerTracking'] = [ordered]@{
            SchemaVersion = 1
            Artifacts     = [ordered]@{
              $autoKey = [ordered]@{
                RequestIdentity       = ''
                SourceIdentity        = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([string]$inst0.InstallerUrl)))
                VersionReaderIdentity = ''
                ValidatorKind         = 'ETag'
                ValidatorName         = 'ETag'
                AcceptedValues        = @($prior.ETag)
                Sha256                = [string]$inst0.InstallerSha256
                Version               = [string]$v2Prior.Version
                RealVersion           = ''
              }
            }
          }
        }
        [ordered]@{ StateFormat = 2; State = $v2Prior } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
        $seededLogs = 1
      } else {
        $prior | ConvertTo-Yaml -OutFile "$work/State.yaml"
      }
    }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      Add-QueueRecord -Message $Message -AsMarkdown:$AsMarkdown -QueueKey $QueueKey -SessionKey $SessionKey
    }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Offline replay requires local reference manifests.' }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature {
      [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
    }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      [string]$Uri | Should -BeExactly $abc
      $Method | Should -BeExactly 'GET'
      $UserAgent | Should -BeExactly $fixture.userAgent
      $events.Add('Probe')
      @{ StatusCode = 200; Headers = @{ ETag = $case.probeETag ?? $case.etag }; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      [string]$Uri | Should -BeExactly $abc
      $events.Add('Download')
      [IO.File]::WriteAllText($DestinationPath, $case.body)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = "ETag: $($case.etag)" }
    }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      [string]$Uri | Should -BeIn @('https://cdn.test/setup.exe', 'https://cdn.test/setup.msi')
      $events.Add("ManifestDownload:$Uri")
      [IO.File]::WriteAllText($DestinationPath, "fixture:$Uri")
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = '' }
    }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate {
      $events.Add("Date:$Uri")
      @{ Headers = @{ 'Last-Modified' = 'Thu, 15 Jan 2026 12:00:00 GMT' } }
    }
    Mock Get-Date -ModuleName WinGetManifestUpdate -ParameterFilter { !$PSBoundParameters.Count } {
      [datetime]'2026-01-15'
    }
    $taskConfig = if ($UseTaskProvider -or $PrismOnly) {
      Copy-Item -LiteralPath "$RunPath/scripts/$name/Config.yaml" -Destination $work
      Get-Content -LiteralPath "$work/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    } else { @{ WinGetIdentifier = $name; Skip = $false } }
    $taskConfig['CheckVersionOnly'] = [bool]$case.checkVersionOnly
    $beforeDisk = [ordered]@{}
    foreach ($f in Get-ChildItem -LiteralPath $work -Filter '*.yaml' -File | Sort-Object Name) {
      $beforeDisk[$f.Name] = (Get-FileHash -LiteralPath $f.FullName).Hash
    }
    $task = $null
    $scope = $null
    $previousStorage = Get-Variable DumplingsSessionStorage -Scope Global -ErrorAction Ignore
    $previousValue = $previousStorage.Value
    try {
      if ($UseTaskProvider) {
        $scope = $runScope.CreateChild($name)
        $binding = if ($usePrismBinding -and $StagedEvidenceRoot) {
          # The real staged binding and registry are owned by the isolated source worker.
          [pscustomobject]@{
            ScriptPath = "$PSScriptRoot/prism-source/Read-IsolatedRelease.ps1"
            Options    = $prismConfig.Source
            Services   = @{ StageRoot = $StageRoot; Fixture = $releaseFixturePath; Evidence = $dir }
          }
        } elseif ($usePrismBinding) {
          $prismBinding
        }
        $pub = & "$PSScriptRoot/New-OfflineLocalPublication.ps1" -RepoPath "$PSScriptRoot/reference"
        $Global:DumplingsSessionStorage = @{ SourceBinding = $binding; TaskScope = $scope }
        $task = New-DumplingsProviderTask -Name $taskConfig.Type -Properties @{ Name = $name; Path = $work; Config = $taskConfig; Services = @{ publish = @($pub) } } -Scope $scope
        Invoke-DumplingsProviderTask -Task $task -Preference $Global:DumplingsPreference -ErrorAction Stop
        $task.InvocationSucceeded | Should -BeTrue
      } else {
        $pub = & "$PSScriptRoot/New-OfflineLocalPublication.ps1" -RepoPath "$PSScriptRoot/reference"
        $task = [PackageTask]::new($name, $work, $taskConfig)
        $task | Add-Member -NotePropertyName Services -NotePropertyValue @{ publish = @($pub) } -Force
        Invoke-Script $task
      }
      if ($kind -eq 'ordinary') { @($events -ceq 'Release').Count | Should -Be 1 }
      $files = [ordered]@{}
      foreach ($file in Get-ChildItem $dir -Filter '*.yaml' -File -Recurse | Where-Object FullName -like "$dir\WinGet\*") {
        $files[[IO.Path]::GetRelativePath($dir, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
      }
      $logs = @(Get-ChildItem "$work/Log_*.yaml")
      $persistedState = if ($UseTaskProvider) {
        if (Test-Path -LiteralPath "$work/Log_1.yaml" -PathType Leaf) {
          (Get-Content -LiteralPath "$work/Log_1.yaml" -Raw | ConvertFrom-Yaml -Ordered).State
        }
      } elseif (Test-Path -LiteralPath "$work/State.yaml" -PathType Leaf) {
        Get-Content -LiteralPath "$work/State.yaml" -Raw | ConvertFrom-Yaml -Ordered
      }
      $record = [ordered]@{
        state = $task.CurrentState; status = $task.Status; logs = $task.Logs
        events = $events; printed = $printed; messages = $messages; manifests = $files
        stateOnDisk = $persistedState
        logOnDisk   = if ($logs.Count -gt $seededLogs) { Get-Content -LiteralPath $logs[-1].FullName -Raw | ConvertFrom-Yaml -Ordered }
      }
      if ($StagedEvidenceRoot) {
        $record['release'] = Get-PrismReleaseObservation $global:ReplayPrismRelease
        $record['candidate'] = $task.PendingTaskUpdate.CandidateState
        $releaseTime = $record['candidate'].ReleaseTime
        $record['candidateReleaseTimeType'] = if ($null -ne $releaseTime) { $releaseTime.GetType().FullName }
        $record['candidateReleaseTimeKind'] = if ($releaseTime -is [datetime]) { $releaseTime.Kind.ToString() }
        $record['status'] -join '|' | Should -BeExactly $case.expected.status
        $record['candidate'].Version | Should -BeExactly '2.0'
        if ($case.expected.enriched) {
          $record['candidateReleaseTimeType'] | Should -BeExactly 'System.DateTime'
          $record['candidateReleaseTimeKind'] | Should -BeExactly 'Utc'
          $record['candidate'].ReleaseTime.ToString('o') | Should -BeExactly '2026-01-15T12:00:00.0000000Z'
        } else {
          $record['candidate'].Contains('ReleaseTime') | Should -BeFalse
        }
      }
      $record | ConvertTo-Json -Depth 80 | Set-Content "$dir/observed.json"
      $submit = 'Submit' -in $case.expected.effects
      $files.Count | Should -Be $(if ($submit) { 4 } else { 0 })
      if ($UseTaskProvider) {
        $task.PublicationResults.Count | Should -Be ([int]$submit)
        if ($submit) { $task.PublicationResults[0].Status | Should -BeExactly 'Planned' }
      }
      $printed.Count | Should -Be ([int]('Print' -in $case.expected.effects))
      ($messages.Count -gt 0) | Should -Be ('Message' -in $case.expected.effects)
      # Dry mode must not create or alter state files on disk.
      $logs.Count | Should -Be $seededLogs
      $afterDisk = [ordered]@{}
      foreach ($f in Get-ChildItem -LiteralPath $work -Filter '*.yaml' -File | Sort-Object Name) {
        $afterDisk[$f.Name] = (Get-FileHash -LiteralPath $f.FullName).Hash
      }
      Test-ObjectValueEqual $beforeDisk $afterDisk | Should -BeTrue
    } finally {
      if ($scope) {
        if ($previousStorage) { $Global:DumplingsSessionStorage = $previousValue }
        else { Remove-Variable DumplingsSessionStorage -Scope Global -ErrorAction Ignore }
        $scope.Dispose()
      } elseif ($task) {
        $task.Dispose()
      }
      Remove-Variable ReplayPrismRelease -Scope Global -ErrorAction Ignore
    }
  }
}
