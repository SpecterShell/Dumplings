#Requires -Version 7.4
BeforeDiscovery {
  $cases = (Get-Content -Raw "$PSScriptRoot/../task-state/explicit-state.v1.json" | ConvertFrom-Json -AsHashtable).cases
}

Describe 'Explicit task effects' -Tag Unit, Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../..").Path
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    . "$PSScriptRoot/FunctionalContext.ps1"
    $saved = @{}
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput') {
      $v = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($v) { $saved[$name] = $v.Value }
    }
    $oldToken = $env:TG_BOT_TOKEN
    $oldChat = $env:TG_CHAT_ID
    $env:TG_BOT_TOKEN = 'offline'
    $env:TG_CHAT_ID = 'offline'
  }
  BeforeEach {
    $spec = Get-Content -Raw "$PSScriptRoot/../task-state/explicit-state.v1.json" | ConvertFrom-Json -AsHashtable
    $dir = Join-Path $TestDrive ([guid]::NewGuid())
    $task = New-DecisionTestContext -Path $dir -Config $spec.config
    $a = $task.CurrentState = Copy-Object $spec.contextState
    $b = Copy-Object $spec.overrideState
    $task.LastState = @{ Version = '0.5'; Locale = @(); Installer = @() }
    $queue = [Collections.Generic.List[object]]::new()
    $claims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{ __DumplingsWinGetSubmissionClaims = $claims })
    $Global:DumplingsOutput = Join-Path $dir 'out'
    $Global:DumplingsPreference = @{
      EnableWrite = $true; EnableMessage = $true; EnableSubmit = $true; Dry = $true; SkipInstallerAnalysis = $true
      WinGetOriginRepoOwner = 'offline'; LocalRepoPath = Join-Path $dir 'repo'
    }
    Mock Add-MessageQueueRequest -ModuleName MessageQueue {
      [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
      $queue.Add(@{ Text = $Payload.Message; Markdown = [bool]$Payload.AsMarkdown; Key = $QueueKey; Session = $SessionKey })
      [pscustomobject]@{ State = 'Queued' }
    }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = $null } }
    Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Unexpected remote repository lookup' }
    Mock Find-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'Unexpected pull request lookup in dry mode' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Unexpected installer download' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date probe' }
    # Exercise the real hash/manifest path without consulting Windows certificate services.
    if (Get-Command Register-PackageTaskInstallerSignature -ErrorAction Ignore) {
      Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    }
  }
  AfterEach {
    $task.ArtifactOwner.Dispose()
    Should -Invoke Get-WinGetGitHubBranch -ModuleName WinGetSubmission -Exactly -Times 0
    Should -Invoke Find-WinGetGitHubPullRequest -ModuleName WinGetSubmission -Exactly -Times 0
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Exactly -Times 0
    Should -Invoke Get-WebResponseHeader -ModuleName WinGetManifestUpdate -Exactly -Times 0
  }
  AfterAll {
    $env:TG_BOT_TOKEN = $oldToken
    $env:TG_CHAT_ID = $oldChat
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput') {
      if ($saved.Contains($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  Context 'State writes' {
    It 'persists <id> in the linked log without replacing ambient state' -ForEach $cases {
      Mock Write-Log -ModuleName TaskEffects {
        [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
      }
      $argsForWrite = @{ Context = $task }
      $expected = $a
      if ($currentStateArgument -ne 'omitted') {
        $argsForWrite.CurrentState = $b
        $argsForWrite.LastState = $null
        $expected = $b
      }
      Write-DumplingsTaskState @argsForWrite
      $state = Get-Item -LiteralPath "$dir/State.yaml"
      $state.LinkType | Should -Be 'SymbolicLink'
      $logs = @(Get-ChildItem -LiteralPath $dir -Filter 'Log_*.yaml')
      $logs.Count | Should -Be 1
      $state.ResolveLinkTarget($true).FullName | Should -BeExactly $logs[0].FullName
      $written = Get-Content -LiteralPath $state.FullName -Raw | ConvertFrom-Yaml -Ordered
      (Test-ObjectValueEqual $written $expected) | Should -BeTrue
      [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
      (Test-ObjectValueEqual $a $spec.contextState) | Should -BeTrue
      (Test-ObjectValueEqual $b $spec.overrideState) | Should -BeTrue
      $queue.Count | Should -Be 0
      $claims.Count | Should -Be 0
    }
  }

  Context 'Queued messages' {
    It 'opts into follow-up logs without bypassing the transport permission gate' {
      Send-DumplingsTaskMessage -Context $task
      $task.MessageEnabled | Should -BeFalse
      $Global:DumplingsPreference.EnableMessage = $false
      Send-DumplingsTaskMessage -Context $task -FollowLog
      $task.MessageEnabled | Should -BeTrue
      Write-DumplingsTaskLog -Context $task -Message 'locally recorded' -Level Info
      $queue.Count | Should -Be 1
      $Global:DumplingsPreference.EnableMessage = $true
      Write-DumplingsTaskLog -Context $task -Message 'now queued' -Level Info
      $queue.Count | Should -Be 2
      $queue[1].Text | Should -Match 'now queued'
    }
    It 'queues a detached <id> payload and coalesces the identical state call' -ForEach $cases {
      $task.Logs.Add('ambient log')
      $argsForSend = @{ Context = $task }
      if ($currentStateArgument -ne 'omitted') {
        $argsForSend += @{ CurrentState = $b; LastState = $null; StatusFlags = @('Updated'); Logs = @('override log') }
      }
      Send-DumplingsTaskMessage @argsForSend
      Send-DumplingsTaskMessage @argsForSend
      $queue.Count | Should -Be 1
      $queue[0].Markdown | Should -BeTrue
      $queue[0].Key | Should -Not -BeNullOrEmpty
      $queue[0].Session | Should -BeExactly $queue[0].Key
      foreach ($literal in $messageContains) { $queue[0].Text.Contains($literal) | Should -BeTrue -Because "the queued payload must contain '$literal'" }
      foreach ($literal in $messageExcludes) { $queue[0].Text.Contains($literal) | Should -BeFalse -Because "the queued payload must exclude '$literal'" }
      [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
      (Test-ObjectValueEqual $a $spec.contextState) | Should -BeTrue
      (Test-ObjectValueEqual $b $spec.overrideState) | Should -BeTrue
      if ($currentStateArgument -ne 'omitted') {
        $queue[0].Text | Should -Match 'override log'
        $queue[0].Text | Should -Not -Match 'ambient log'
        $b.Locale[0].Value = 'changed after enqueue'
        $queue[0].Text.Contains($notesExpected) | Should -BeTrue
      } else { $queue[0].Text | Should -Match 'ambient log' }
      Test-Path -LiteralPath "$dir/State.yaml" | Should -BeFalse
    }
    It 'does not coalesce custom notifications with each other or a state message' {
      Send-DumplingsTaskMessage -Context $task
      Send-DumplingsTaskMessage -Context $task -Message 'custom'
      Send-DumplingsTaskMessage -Context $task -Message 'custom'
      Send-DumplingsTaskMessage -Context $task
      $queue.Count | Should -Be 3
      foreach ($item in $queue[1..2]) {
        $item.Text | Should -BeExactly 'custom'
        $item.Markdown | Should -BeFalse
        $item.Key | Should -BeNullOrEmpty
        $item.Session | Should -BeNullOrEmpty
      }
    }
  }

  Context 'Dry submission' {
    It 'serializes <id> and hashes borrowed bytes without adopting them' -ForEach $cases {
      Mock Read-WinGetLocalManifestContent -ModuleName WinGetLocalRepo {
        [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
        Get-Content -LiteralPath $Path -Raw -Encoding utf8
      }
      $package = $spec.config.WinGetIdentifier
      $repo = Join-Path $Global:DumplingsPreference.LocalRepoPath 'manifests'
      $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $package -PackageVersion $spec.referenceManifest.PackageVersion -RootPath $repo
      $null = New-Item -ItemType Directory -Path $leaf -Force
      $spec.referenceManifest | ConvertTo-Yaml -OutFile (Join-Path $leaf "$package.yaml")
      $argsForSubmit = @{ Context = $task }
      $inputState = $null
      $hash = $a.Installer[0].InstallerSha256
      if ($currentStateArgument -ne 'omitted') {
        # Nested submission logging must not queue the unrelated ambient release.
        $task.MessageEnabled = $true
        $file = Join-Path $TestDrive 'borrowed.bin'
        [IO.File]::WriteAllText($file, 'known fixture bytes')
        $hash = (Get-FileHash -LiteralPath $file).Hash
        $files = @{ $installerUrlExpected = $file }
        $inputState = Copy-Object $b
        $inputState.Installer[0].Remove('InstallerSha256')
        $argsForSubmit += @{ CurrentState = $inputState; LastState = $null; InstallerFiles = $files }
      }
      Submit-DumplingsTaskManifest @argsForSubmit
      if ($inputState) { $inputState.Installer[0].Contains('InstallerSha256') | Should -BeFalse }
      $claims[$package] | Should -BeExactly $task.Name
      $out = Join-Path $Global:DumplingsOutput 'WinGet' $package $packageVersionExpected
      $model = Read-WinGetLocalManifests -PackageIdentifier $package -Path $out | ConvertFrom-WinGetManifestYaml
      $model.PackageVersion | Should -BeExactly $packageVersionExpected
      $model.Installers.Count | Should -Be 1
      $model.Installers[0].InstallerUrl | Should -BeExactly $installerUrlExpected
      $model.Installers[0].InstallerSha256 | Should -BeExactly $hash
      $model.DefaultLocalization.ReleaseNotes | Should -BeExactly $notesExpected
      [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
      (Test-ObjectValueEqual $a $spec.contextState) | Should -BeTrue
      (Test-ObjectValueEqual $b $spec.overrideState) | Should -BeTrue
      $task.InstallerFiles.Count | Should -Be 0
      Test-Path -LiteralPath "$dir/State.yaml" | Should -BeFalse
      $queue.Count | Should -Be 0
      if ($currentStateArgument -ne 'omitted') {
        $files[$installerUrlExpected] | Should -BeExactly $file
        $task.ArtifactOwner.Dispose()
        [IO.File]::ReadAllText($file) | Should -BeExactly 'known fixture bytes'
      }
    }
  }

  It 'does not let explicit snapshots grant write, message or submission permission' {
    $Global:DumplingsPreference.EnableWrite = $false
    $Global:DumplingsPreference.EnableMessage = $false
    $Global:DumplingsPreference.EnableSubmit = $false
    Write-DumplingsTaskState -Context $task -CurrentState $b
    Send-DumplingsTaskMessage -Context $task -CurrentState $b
    Submit-DumplingsTaskManifest -Context $task -CurrentState $b
    $queue.Count | Should -Be 0
    $claims.Count | Should -Be 0
    @(Get-ChildItem -LiteralPath $dir).Name | Should -Be 'Script.ps1'
    Test-Path -LiteralPath $Global:DumplingsOutput | Should -BeFalse
    [object]::ReferenceEquals($task.CurrentState, $a) | Should -BeTrue
  }
}
