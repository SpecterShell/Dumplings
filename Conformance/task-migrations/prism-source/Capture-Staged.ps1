#Requires -Version 7.6
param (
  [Parameter(Mandatory)][string]$RunDirectory,
  [Parameter(Mandatory)][string]$StageRoot,
  [Parameter(Mandatory)][string]$ReleasePath
)

BeforeDiscovery {
  $fixture = Get-Content -LiteralPath "$PSScriptRoot/../../task-decisions/ordinary.v1.json" -Raw | ConvertFrom-Json -AsHashtable
  $cases = foreach ($phase in 'Before', 'Compare') {
    foreach ($case in $fixture.cases) { @{ Phase = $phase; Case = $case; Id = $case.id } }
  }
}

Describe 'Offline Prism task replay' {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").ProviderPath
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
    Import-Module "$root/Core/Libraries/Framework.psm1"
    Import-Module "$root/Core/Libraries/TaskProviders.psm1"
    . "$PSScriptRoot/ReleaseObservation.ps1"

    function Invoke-FrozenPrismScript($this) { & $this.ScriptPath }
  }

  It '<Phase>/<Id>' -ForEach $cases {
    $directory = Join-Path $RunDirectory $Phase $Case.id
    $work = (New-Item -ItemType Directory -Path "$directory/task" -Force).FullName
    $source = if ($Phase -eq 'Before') { "$PSScriptRoot/baseline" } else { "$root/Tasks/qyzhg.Prism" }
    Copy-Item -LiteralPath "$source/Script.ps1", "$source/Config.yaml" -Destination $work
    $config = Get-Content -LiteralPath "$work/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $config['CheckVersionOnly'] = [bool]$Case.checkVersionOnly
    $seededLogs = 0
    if ($Case.last) {
      $priorState = [ordered]@{ Version = $Case.last.version; Installer = @($Case.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() }
      [ordered]@{ StateFormat = 2; State = $priorState } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
      $seededLogs = 1
    }
    $beforeDisk = [ordered]@{}
    foreach ($f in Get-ChildItem -LiteralPath $work -Filter '*.yaml' -File | Sort-Object Name) {
      $beforeDisk[$f.Name] = (Get-FileHash -LiteralPath $f.FullName).Hash
    }

    $global:ReplayEvents = $events = [Collections.Generic.List[string]]::new()
    $printed = [Collections.Generic.List[string]]::new()
    $messages = [Collections.Generic.List[object]]::new()
    $global:DumplingsOutput = $directory
    $global:DumplingsCache = $work
    $global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
    $global:DumplingsPreference = @{
      Dry = $true; EnableWrite = ($Phase -eq 'Compare'); EnableMessage = $true; EnableSubmit = $true
      Force = [bool]$Case.force; SkipInstallerAnalysis = $true
      LocalRepoPath = "$PSScriptRoot/../reference"; WinGetOriginRepoOwner = 'offline'
    }
    $release = Get-Content -LiteralPath $ReleasePath -Raw | ConvertFrom-Json
    Mock Invoke-GitHubApi {
      if ($Phase -ne 'Before') { throw 'Current Prism must use its configured source provider.' }
      [string]$Uri | Should -BeExactly 'https://api.github.com/repos/qyzhg/prism/releases/latest'
      $events.Add('Release')
      $global:ReplayPrismRelease = $release
      $release
    }
    Mock Write-Log -ModuleName TaskEffects {
      if ($Object -like 'Writing current state to log file *') { $events.Add('Write') }
      if ($Object -ceq 'Submitting WinGet manifests') { $events.Add('Submit') }
      if ($Object -ceq 'Running in dry mode. Exiting...') { $events.Add('DryReturn') }
    }
    Mock Show-Markdown -ModuleName TaskEffects { $events.Add('Print'); $printed.Add($InputObject) }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      $events.Add('Queue')
      $messages.Add([ordered]@{ text = $Message; markdown = [bool]$AsMarkdown; queue = $QueueKey; session = $SessionKey })
      @{ State = 'Queued' }
    }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Offline replay requires local reference manifests.' }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature {
      [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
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
    Mock Get-Date -ModuleName WinGetManifestUpdate -ParameterFilter { !$PSBoundParameters.Count } { [datetime]'2026-01-15' }

    $pub = & "$PSScriptRoot/../New-OfflineLocalPublication.ps1" -RepoPath "$PSScriptRoot/../reference"
    $task = New-DumplingsPackageTaskContext -Properties @{ Name = 'qyzhg.Prism'; Path = $work; Config = $config; Services = @{ publish = @($pub) } }
    $scope = [Dumplings.Core.ResourceScope]::new('Prism replay')
    $scope.Own($task.ArtifactOwner)
    try {
      if ($Phase -eq 'Before') { Invoke-FrozenPrismScript $task }
      else {
        $config.Source.Provider | Should -BeExactly 'github-release'
        $config.Source.Options.Repository | Should -BeExactly 'qyzhg/prism'
        $global:DumplingsSessionStorage = @{
          SourceBinding = [pscustomobject]@{
            ScriptPath = "$PSScriptRoot/Read-IsolatedRelease.ps1"
            Options    = $config.Source
            Services   = @{ StageRoot = $StageRoot; Fixture = $ReleasePath; Evidence = $directory }
          }
          TaskScope     = $scope
        }
        Invoke-DumplingsProviderTask -Task $task -Preference $global:DumplingsPreference -ErrorAction Stop
        $task.InvocationSucceeded | Should -BeTrue
      }

      @($events -ceq 'Release').Count | Should -Be 1
      $manifests = [ordered]@{}
      foreach ($file in Get-ChildItem -LiteralPath "$directory/WinGet" -Filter '*.yaml' -File -Recurse -ErrorAction SilentlyContinue | Sort-Object FullName) {
        $manifests[[IO.Path]::GetRelativePath($directory, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
      }
      $logs = @(Get-ChildItem -LiteralPath $work -Filter 'Log_*.yaml')
      $candidate = $task.PendingTaskUpdate.CandidateState
      $candidate.Version | Should -BeExactly '2.0'
      ($task.Status -join '|') | Should -BeExactly $Case.expected.status
      if ($Case.expected.enriched) {
        $candidate.ReleaseTime.GetType().FullName | Should -BeExactly 'System.DateTime'
        $candidate.ReleaseTime.Kind.ToString() | Should -BeExactly 'Utc'
        $candidate.ReleaseTime.ToString('o') | Should -BeExactly '2026-01-15T12:00:00.0000000Z'
      } else { $candidate.Contains('ReleaseTime') | Should -BeFalse }
      $submit = 'Submit' -in $Case.expected.effects
      $manifests.Count | Should -Be $(if ($submit) { 4 } else { 0 })
      $task.PublicationResults.Count | Should -Be ([int]$submit)
      if ($submit) { $task.PublicationResults[0].Status | Should -BeExactly 'Planned' }
      @($events -eq 'Write').Count | Should -Be 0
      $task.PendingTaskUpdate.ShouldWrite | Should -Be ('Write' -in $Case.expected.effects)
      $printed.Count | Should -Be ([int]('Print' -in $Case.expected.effects))
      ($messages.Count -gt 0) | Should -Be ('Message' -in $Case.expected.effects)
      $logs.Count | Should -Be $seededLogs
      $afterDisk = [ordered]@{}
      foreach ($f in Get-ChildItem -LiteralPath $work -Filter '*.yaml' -File | Sort-Object Name) {
        $afterDisk[$f.Name] = (Get-FileHash -LiteralPath $f.FullName).Hash
      }
      Test-ObjectValueEqual $beforeDisk $afterDisk | Should -BeTrue
      $state = Copy-Object $task.CurrentState
      if ($Phase -ceq 'Before') {
        # V1 mirrors signer history into release state; V2 keeps it separate.
        $null = $state.Remove('InstallerSignatures')
      }
      [ordered]@{
        state = $state; status = $task.Status; logs = $task.Logs
        events = $events; printed = $printed; messages = $messages; manifests = $manifests
        stateOnDisk              = if (Test-Path -LiteralPath "$work/State.yaml") { Get-Content -LiteralPath "$work/State.yaml" -Raw | ConvertFrom-Yaml -Ordered }
        logOnDisk                = if ($logs) { Get-Content -LiteralPath $logs[0].FullName -Raw | ConvertFrom-Yaml -Ordered }
        release                  = Get-PrismReleaseObservation $global:ReplayPrismRelease
        candidate                = $candidate
        candidateReleaseTimeType = if ($null -ne $candidate.ReleaseTime) { $candidate.ReleaseTime.GetType().FullName }
        candidateReleaseTimeKind = if ($candidate.ReleaseTime -is [datetime]) { $candidate.ReleaseTime.Kind.ToString() }
      } | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath "$directory/observed.json"
    } finally {
      Remove-Variable DumplingsSessionStorage, ReplayPrismRelease, ReplayEvents -Scope Global -ErrorAction Ignore
      $scope.Dispose()
    }
  }
}
