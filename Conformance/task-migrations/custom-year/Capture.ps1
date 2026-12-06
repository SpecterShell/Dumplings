#Requires -Version 7.4
param ([Parameter(Mandatory)][hashtable[]]$Plans, [Parameter(Mandatory)][string]$EvidencePath)

Describe 'Altova year policy dry manifest replay' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module powershell-yaml -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    . "$PSScriptRoot/../custom/NativeReplay.ps1"
    . "$PSScriptRoot/Cases.ps1"
    $cases = @(Get-YearCases)
    $url = 'https://cdn.test/setup.exe'
    function global:Write-Log {
      param([Parameter(ValueFromPipeline)]$Object, $Level)
      process {
        if ($Object -like 'Writing current state to log file *') { $global:CustomYearEvents.Add('Write') }
        if ($Object -ceq 'Submitting WinGet manifests') { $global:CustomYearEvents.Add('Submit') }
        if ($Object -ceq 'Running in dry mode. Exiting...') { $global:CustomYearEvents.Add('DryReturn') }
      }
    }
    function Show-Markdown {
      param([Parameter(ValueFromPipeline)]$InputObject)
      process { $global:CustomYearEvents.Add('Print'); $printed.Add($InputObject) }
    }
    Mock Show-Markdown -ModuleName TaskEffects { $global:CustomYearEvents.Add('Print'); $printed.Add($InputObject) }
    function Read-Installer {
      $this.CurrentState.Version = $case.Version
      $this.InstallerFiles[$url] = $payload
      $global:CustomYearEvents.Add('Read')
    }
    function Get-ReleaseNotes {
      $this.CurrentState.ReleaseTime = '2026-01-15'
      $this.CurrentState.Locale += @{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Offline release' }
      $global:CustomYearEvents.Add('Notes')
    }
    function Invoke-YearTail($this, $code) { & $code }

    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock New-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Replay attempted a push.' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Replay attempted a download.' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Replay attempted a network header request.' }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature {
      [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
    }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      $global:CustomYearEvents.Add('Queue')
      $messages.Add(@{
          Key = $QueueKey; Session = $SessionKey; Text = $Message
          Written       = Test-Path -LiteralPath "$work/State.yaml"
          RenameEntries = @($task.CurrentState.Locale.Where({ $_.Key -eq 'PackageName' })).Count
          Logs          = $task.Logs.ToArray()
        })
      @{ State = 'Queued' }
    }

    function Get-YearObservation($code, $case, $config, $reference, $payload, $work, [switch]$Legacy) {
      $ErrorActionPreference = 'Stop'
      $null = New-Item $work -ItemType Directory -Force
      $Global:DumplingsOutput = "$work/output"
      $Global:DumplingsPreference = @{
        Dry = $true; EnableWrite = !$case.NoWrite; EnableMessage = !$case.NoMessage; EnableSubmit = !$case.NoSubmit
        SkipInstallerAnalysis = $true; LocalRepoPath = $reference; WinGetOriginRepoOwner = 'offline'
      }
      if ($case.ContainsKey('Force')) { $Global:DumplingsPreference.Force = $case.Force }
      $claims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new()
      $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = $claims }
      $global:CustomYearEvents = [Collections.Generic.List[string]]::new()
      $printed = [Collections.Generic.List[object]]::new()
      $messages = [Collections.Generic.List[object]]::new()
      $properties = @{ Name = 'YearReplay'; Path = $work; Config = Copy-Object $config }
      $task = if ($Legacy) { [PackageTask]::new($properties) }
      else { New-DumplingsPackageTaskContext -Properties $properties }
      $task.CurrentState.Installer = @([ordered]@{ Architecture = 'x64'; InstallerUrl = $url })
      $task.CurrentState.Hash = (Get-FileHash -LiteralPath $payload).Hash
      if ($case.Prior) {
        $task.Status.Clear()
        $task.LastState.Version = $case.Prior
        $task.LastState.Hash = $case.SameHash ? $task.CurrentState.Hash : ('A' * 64)
        $task.LastState.Installer = @(@{ InstallerUrl = $case.ChangedUrl ? "${url}?prior" : $url })
      }
      $failure = $null
      try { Invoke-YearTail $task $code } catch { $failure = $_.Exception.GetBaseException().Message }
      finally {
        if ($Legacy) { $task.Dispose() }
        else { $task.ArtifactOwner.Dispose() }
      }
      if ($failure -cne $case.Error) { throw "$($case.Id): unexpected error: $failure" }
      $manifestFiles = @(Get-ChildItem "$work/output" -Recurse -File -Filter '*.yaml' -ErrorAction Ignore)
      $manifests = @{}
      foreach ($file in $manifestFiles) {
        $manifests[[IO.Path]::GetRelativePath("$work/output", $file.FullName)] = Get-Content $file.FullName -Raw | ConvertFrom-Yaml -Ordered
      }
      @{
        Events = $global:CustomYearEvents.ToArray(); Flags = $task.Status -join '|'; Logs = $task.Logs.ToArray()
        Printed = $printed.ToArray(); Queues = $messages.ToArray(); FollowLog = $task.MessageEnabled
        IgnorePRCheck = [bool]$task.Config.IgnorePRCheck; TargetOverride = $task.Config.WinGetNewPackageIdentifier
        Claims = @($claims.Keys); Manifests = $manifests
        State = if (Test-Path -LiteralPath "$work/State.yaml") { Get-Content "$work/State.yaml" -Raw | ConvertFrom-Yaml -Ordered }
      }
    }
  }

  It 'preserves policy for <Id>' -ForEach $Plans {
    $ErrorActionPreference = 'Stop'
    $dir = (New-Item "$TestDrive/$Id" -ItemType Directory).FullName
    $reference = "$dir/reference"
    $payload = "$dir/payload.exe"
    $null = New-Item "$dir/Script.ps1" -ItemType File
    [IO.File]::WriteAllText($payload, 'Synthetic installer bytes; never executed.')
    $identifier = $Config.WinGetIdentifier
    $name = "$Id 2025"
    $model = New-WinGetManifestModel -PackageIdentifier $identifier -PackageVersion '1.0' -ManifestVersion '1.12.0' -InstallerDefaults @{} -Installers @(
      @{ Architecture = 'x64'; InstallerType = 'nullsoft'; InstallerUrl = $url; InstallerSha256 = 'A' * 64 }
    ) -DefaultLocalization @{ PackageLocale = 'en-US'; Publisher = 'Altova'; PackageName = $name; License = 'Proprietary'; ShortDescription = 'Offline fixture' }
    $model | ConvertTo-WinGetManifestYaml | Add-WinGetLocalManifests -PackageIdentifier $identifier -PackageVersion '1.0' -RootPath "$reference/manifests"
    $old = [scriptblock]::Create($Before)
    # The frozen year proposal left the force/new guards outside its migration.
    $nativeTail = $After.Replace('$this.Write()', 'Write-DumplingsTaskState -Context $this').
    Replace('$this.Message()', 'Send-DumplingsTaskMessage -Context $this -FollowLog').
    Replace('$this.Submit()', 'Submit-DumplingsTaskManifest -Context $this')
    $new = ConvertTo-NativeCustomReplay ([scriptblock]::Create($nativeTail))
    $observations = [ordered]@{}
    $selected = if ($Full) { $cases } else { $cases.Where({ $_.Id -eq 'updated-new-year' }) }
    foreach ($case in $selected) {
      # Share the reference, but not installer copies: the legacy context owns its cached file.
      foreach ($route in 'before', 'after') {
        $work = (New-Item "$dir/$($case.Id)/$route" -ItemType Directory -Force).FullName
        $null = New-Item "$work/Script.ps1" -ItemType File
        $workPayload = Join-Path $work 'payload.exe'
        Copy-Item -LiteralPath $payload -Destination $workPayload
        $result = Get-YearObservation ($route -eq 'before' ? $old : $new) $case $Config $reference $workPayload $work -Legacy:($route -eq 'before')
        $observations["$($case.Id)/$route"] = $result
      }
      $a = $observations["$($case.Id)/before"]
      $b = $observations["$($case.Id)/after"]
      foreach ($field in $a.Keys) {
        if (!(Test-ObjectValueEqual $a[$field] $b[$field])) { throw "$($case.Id) differs in $field" }
      }
      $write = $case.Write -and !$case.NoWrite
      $submit = $case.Publish -and !$case.NoSubmit
      $queue = $case.Publish -and !$case.NoMessage
      $year = $case.Version.Split('.')[0]
      $target = $identifier -replace '(?<=\.)2025(?=\.|$)', $year
      $rename = $case.Publish -and $year -ne '2025'
      if ($b.Flags -cne $case.Flags -or $b.FollowLog -ne [bool]$case.Publish -or
        $b.IgnorePRCheck -ne [bool]$case.Rebuild -or [bool]$b.State -ne $write -or
        $b.Printed.Count -ne [int][bool]$case.Write -or [bool]$b.Queues.Count -ne $queue -or
        [bool]$b.Manifests.Count -ne $submit -or $b.TargetOverride -cne $(if ($rename) { $target })) {
        throw "$($case.Id): unexpected policy outcome."
      }
      if ($write -and ($b.State.Version -cne $case.Version -or $b.State.Locale.Key -contains 'PackageName')) {
        throw "$($case.Id): write should precede the rename."
      }
      if ($queue) {
        if ($b.Queues[0].Key -cne "PackageState:${identifier}:0" -or $b.Queues[0].Session -cne $b.Queues[0].Key -or
          $b.Queues[0].Written -ne $write -or $b.Queues[0].RenameEntries -ne 0 -or
          $b.Queues[0].Logs -contains 'Submitting WinGet manifests') { throw 'Unexpected pre-rename queue snapshot.' }
        if ($submit -and ($b.Queues[-1].Key -cne "PackageState:${target}:0" -or $b.Queues[-1].Session -cne $b.Queues[-1].Key -or
            $b.Queues[-1].RenameEntries -ne [int]$rename -or $b.Queues[-1].Logs -notcontains 'Running in dry mode. Exiting...')) {
          throw 'Unexpected post-rename queue snapshot.'
        }
      }
      if ($submit) {
        $locale = $b.Manifests["WinGet\$target\$($case.Version)\$target.locale.en-US.yaml"]
        if ($b.Claims.Count -ne 1 -or $b.Claims[0] -cne $target -or $locale.PackageIdentifier -cne $target -or
          $locale.PackageName -cne "$Id $year" -or $locale.ReleaseNotes -cne 'Offline release' -or
          $b.Events -notcontains 'DryReturn') { throw "$($case.Id): dry manifest did not apply the PackageName callback and target identifier." }
      }
    }
    $observations | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath "$EvidencePath/$Id.json" -Encoding utf8
  }
}
