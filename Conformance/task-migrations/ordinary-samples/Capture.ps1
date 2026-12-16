#Requires -Version 7.6
param([Parameter(Mandatory)][string]$RunPath, [bool]$UseTaskProvider, [string]$StageRoot)

BeforeDiscovery {
  $cases = foreach ($name in (Get-Content "$PSScriptRoot/sources.json" -Raw | ConvertFrom-Json -AsHashtable).Keys) {
    @{ name = $name; scenario = 'updated' }
    if ($name -eq '4gray.iptvnator') { @{ name = $name; scenario = 'empty-notes' } }
  }
}
Describe 'Ordinary samples with actual dry submission' {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    function Assert-FlatSampleModuleScope {
      $umbrella = Join-Path $root 'Modules/Dumplings.Plugins'
      $prefix = $umbrella + [IO.Path]::DirectorySeparatorChar
      foreach ($module in Get-Module -All) {
        if ($module.Name -eq 'PackageModule' -or ($module.Path -and $module.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase))) {
          throw "Flat sample replay loaded the PackageModule umbrella or checkout source: $($module.Path)"
        }
      }
    }
    if ($StageRoot -and !$UseTaskProvider) { throw 'Flat samples require the task provider.' }
    if ($UseTaskProvider) {
      Import-Module "$root/Core/Libraries/Framework.psm1", "$root/Core/Libraries/TaskProviders.psm1" -ErrorAction Stop
      Initialize-DumplingsTaskProviders
      $runScope = [Dumplings.Core.ResourceScope]::new('ordinary sample replay')
    }
    if ($StageRoot) {
      Assert-FlatSampleModuleScope
      Import-Module powershell-yaml -ErrorAction Stop
      $null = . (Join-Path $StageRoot 'Import-Plugins.ps1')
      Assert-FlatSampleModuleScope
      $modulesPath = (Join-Path $StageRoot 'Modules') + [IO.Path]::DirectorySeparatorChar
      $proof = [ordered]@{}
      foreach ($name in 'New-DumplingsPackageTaskContext', 'Get-DumplingsTaskUpdate', 'Complete-DumplingsTaskUpdate',
        'Show-DumplingsTaskState', 'Submit-DumplingsTaskManifest', 'Update-WinGetManifest', 'Test-WinGetManifest',
        'Invoke-GitHubApi', 'Get-RedirectedUrl', 'Join-Uri', 'ConvertTo-UnescapedUri', 'Convert-MarkdownToHtml', 'Get-TextContent', 'Format-Text') {
        $path = (Get-Command -Name $name -ErrorAction Stop).Module.Path
        if (!$path -or !$path.StartsWith($modulesPath, [StringComparison]::OrdinalIgnoreCase)) {
          throw "$name was not loaded from the flat installation: $path"
        }
        $proof[$name] = $path
      }
      $proof | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $RunPath 'flat-commands.json')
    } else {
      . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
    }
    if (!$UseTaskProvider) {
      . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    }
    function Invoke-Script($this) { & $this.ScriptPath }
    function global:Get-OrdinaryReplaySource($Uri, $command) {
      [string]$Uri | Should -BeExactly $global:SampleSource.source
      $global:SampleEvents.Add("Source:$command")
    }
    function global:Invoke-GitHubApi($Uri) { Get-OrdinaryReplaySource $Uri 'GitHub'; $global:SampleSource.release }
    function global:Invoke-RestMethod($Uri) { Get-OrdinaryReplaySource $Uri 'Feed'; $global:SampleSource.feed }
    function global:Get-RedirectedUrl($Uri) { Get-OrdinaryReplaySource $Uri 'Redirect'; $global:SampleSource.url }
    function global:Show-Markdown {
      param([Parameter(ValueFromPipeline)]$InputObject)
      process { $global:SampleEvents.Add('Print'); $global:SamplePrinted.Add($InputObject) }
    }
    function global:Write-Log {
      param([Parameter(ValueFromPipeline)]$Object, $Level)
      process {
        if ($Object -like 'Writing current state to log file *') { $global:SampleEvents.Add('Write') }
        if ($Object -ceq 'Submitting WinGet manifests') { $global:SampleEvents.Add('Submit') }
        if ($Object -ceq 'Running in dry mode. Exiting...') { $global:SampleEvents.Add('DryReturn') }
      }
    }
  }
  AfterAll {
    if ($runScope) { $runScope.Dispose(); Clear-DumplingsTaskProviders }
    if ($StageRoot) { Assert-FlatSampleModuleScope }
  }
  It '<name>/<scenario>' -ForEach $cases {
    $dir = (New-Item -ItemType Directory "$RunPath/$name/$scenario").FullName
    $work = (New-Item -ItemType Directory "$dir/task").FullName
    Copy-Item -LiteralPath "$RunPath/scripts/$name/Script.ps1", "$RunPath/scripts/$name/Config.yaml" -Destination $work
    $priorState = Get-Content -LiteralPath "$PSScriptRoot/legacy/$name/State.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $seededLogs = 0
    if ($UseTaskProvider) {
      [ordered]@{ StateFormat = 2; State = $priorState } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
      $seededLogs = 1
    } else {
      Copy-Item -LiteralPath "$PSScriptRoot/legacy/$name/State.yaml" -Destination $work
    }
    $beforeDisk = [ordered]@{}
    foreach ($f in Get-ChildItem -LiteralPath $work -Filter '*.yaml' -File | Sort-Object Name) {
      $beforeDisk[$f.Name] = (Get-FileHash -LiteralPath $f.FullName).Hash
    }
    $spec = (Get-Content "$PSScriptRoot/sources.json" -Raw | ConvertFrom-Json -AsHashtable)[$name]
    if ($scenario -eq 'empty-notes') { $spec.release.body = '' }
    $global:SampleSource = $spec
    $global:SampleEvents = $events = [Collections.Generic.List[string]]::new()
    $messages = [Collections.Generic.List[object]]::new()
    $global:SamplePrinted = $printed = [Collections.Generic.List[string]]::new()
    $Global:DumplingsOutput = $dir
    $Global:DumplingsCache = $work
    $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
    $Global:DumplingsPreference = @{
      Dry = $true; EnableWrite = $true; EnableMessage = $true; EnableSubmit = $true; SkipInstallerAnalysis = $true
      LocalRepoPath = "$PSScriptRoot/reference"; WinGetOriginRepoOwner = 'offline'
    }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Missing local reference manifests' }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      $events.Add('Queue')
      $messages.Add([ordered]@{ text = $Message; markdown = [bool]$AsMarkdown; queue = $QueueKey; session = $SessionKey })
      @{ State = 'Queued' }
    }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature {
      [ordered]@{ ObservedAt = '2026-12-01T06:45:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
    }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      ([uri]$Uri).AbsoluteUri | Should -BeExactly ([uri]$spec.url).AbsoluteUri
      $events.Add("Download:$Uri")
      [IO.File]::WriteAllText($DestinationPath, "ordinary-sample:$name")
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = 'Last-Modified: Tue, 01 Dec 2026 06:45:00 GMT' }
    }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate {
      ([uri]$Uri).AbsoluteUri | Should -BeExactly ([uri]$spec.url).AbsoluteUri
      $events.Add("Date:$Method")
      @{ Headers = @{ 'Last-Modified' = 'Tue, 01 Dec 2026 06:45:00 GMT' } }
    }
    Mock Get-Date -ModuleName WinGetManifestUpdate -ParameterFilter { !$PSBoundParameters.Count } { [datetime]'2026-12-01' }
    $scope = $null
    $task = $null
    try {
      $pub = & "$PSScriptRoot/../New-OfflineLocalPublication.ps1" -RepoPath "$PSScriptRoot/reference"
      if ($UseTaskProvider) {
        $scope = $runScope.CreateChild($name)
        $taskConfig = Get-Content -LiteralPath "$work/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
        $task = New-DumplingsProviderTask -Name $taskConfig.Type -Properties @{ Name = $name; Path = $work; Config = $taskConfig; Services = @{ publish = @($pub) } } -Scope $scope
        Invoke-DumplingsProviderTask -Task $task -Preference $Global:DumplingsPreference -ErrorAction Stop
        $task.InvocationSucceeded | Should -BeTrue
      } else {
        $task = [PackageTask]::new($name, $work)
        $task.Services = @{ publish = @($pub) }
        Invoke-Script $task
      }
      $manifests = [ordered]@{}
      foreach ($file in Get-ChildItem "$dir/WinGet" -Recurse -File) {
        $manifests[[IO.Path]::GetRelativePath($dir, $file.FullName)] = (Get-FileHash $file.FullName).Hash
      }
      $logs = @(Get-ChildItem "$work/Log_*.yaml")
      $persistedState = if ($UseTaskProvider) {
        (Get-Content -LiteralPath "$work/Log_1.yaml" -Raw | ConvertFrom-Yaml -Ordered).State
      } elseif (Test-Path -LiteralPath "$work/State.yaml") {
        Get-Content -LiteralPath "$work/State.yaml" -Raw | ConvertFrom-Yaml -Ordered
      }
      $record = [ordered]@{
        state = $task.CurrentState; status = $task.Status; logs = $task.Logs
        events = $events; printed = $printed; messages = $messages; manifests = $manifests
        stateOnDisk = $persistedState
        logOnDisk   = if ($logs.Count -gt $seededLogs) { Get-Content $logs[-1].FullName -Raw | ConvertFrom-Yaml -Ordered }
      }
      $record | ConvertTo-Json -Depth 80 | Set-Content "$dir/observed.json"
      $task.CurrentState.Version | Should -BeExactly $spec.version
      ([uri]$task.CurrentState.Installer[0].InstallerUrl).AbsoluteUri | Should -BeExactly ([uri]$spec.url).AbsoluteUri
      ($task.Status -join '|') | Should -BeExactly 'Updated|Changed'
      @($events -eq 'Print').Count | Should -Be 1
      @($events -like 'Source:*').Count | Should -Be 1
      @($events -like 'Download:*').Count | Should -Be 1
      $printed.Count | Should -Be 1
      $messages.Count | Should -BeGreaterThan 0
      $logs.Count | Should -Be $seededLogs
      $afterDisk = [ordered]@{}
      foreach ($f in Get-ChildItem -LiteralPath $work -Filter '*.yaml' -File | Sort-Object Name) {
        $afterDisk[$f.Name] = (Get-FileHash -LiteralPath $f.FullName).Hash
      }
      Test-ObjectValueEqual $beforeDisk $afterDisk | Should -BeTrue
      $manifests.Count | Should -Be 4
      if ($UseTaskProvider) {
        $task.PublicationResults.Count | Should -Be 1
        $task.PublicationResults[0].Status | Should -BeExactly 'Planned'
      }
      if ($scenario -eq 'empty-notes') {
        if ($task.Config.Ice) { $task.IceSnapshot.MissingFields | Should -Contain 'ReleaseNotes' }
        else { $printed[0] | Should -Match 'No ReleaseNotes' }
      }
      if ($name -eq '4gray.iptvnator' -and $scenario -eq 'updated') {
        ($task.CurrentState.Locale | Where-Object Key -eq 'ReleaseNotes' | Select-Object -First 1).Value | Should -BeExactly 'Fixed playback for local playlists.'
      }
    } finally {
      if ($scope) { $scope.Dispose() }
      elseif ($task) { $task.Dispose() }
    }
  }
}
