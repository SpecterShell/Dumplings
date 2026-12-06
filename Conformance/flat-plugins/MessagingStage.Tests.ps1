#Requires -Version 7.4

Describe 'Messaging owners in a standalone store' -Tag Unit {
  BeforeAll {
    $Root = (Resolve-Path "$PSScriptRoot/../..").Path
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $HookModule = Join-Path $Root 'Core/Libraries/ModuleHooks.psm1'
  }

  It 'keeps the same queue runtime when transport commands are imported repeatedly' {
    $Stage = (& $Build -Destination "$TestDrive/queue owner" -Plugin Messaging.Telegram).FullName
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($Stage)
      $ErrorActionPreference = 'Stop'
      & "$Stage/Import-Plugins.ps1" -Plugin Messaging.Core
      $Queue = (Get-Command MessageQueue\Wait-MessageQueueRequest).Module
      $Runtime = & $Queue { Get-MessageQueueRuntime }
      try {
        1..2 | ForEach-Object { & "$Stage/Import-Plugins.ps1" -Plugin Messaging.Telegram }
        foreach ($Transport in 'Telegram', 'Matrix') {
          $Export = Get-Command "Send-Queued${Transport}Message" -ErrorAction Stop
          if (![object]::ReferenceEquals($Queue, $Export.Module)) {
            throw "The queue no longer owns the $Transport queue command."
          }
          if (-not [object]::ReferenceEquals($Runtime, (& $Export.Module { Get-MessageQueueRuntime }))) {
            throw 'The command is not bound to the existing queue runtime.'
          }
        }
        if (Get-Command Send-MatrixMessage -ListImported -ErrorAction Ignore) { throw 'The unselected direct transport was imported.' }
      } finally {
        Stop-MessageQueue
      }
      'Queue adapter verified'
    } -args $Stage
    $LASTEXITCODE | Should -Be 0
    $Output | Should -Contain 'Queue adapter verified'
  }

  It 'stages <Selection> and verifies its public APIs, target workers, and queue lifecycle offline' -ForEach @(
    @{ Selection = 'Messaging.Core' }
    @{ Selection = 'Messaging.Telegram' }
    @{ Selection = 'Messaging.Matrix' }
    @{ Selection = 'Messaging.Telegram,Messaging.Matrix' }
  ) {
    $Plugins = $Selection.Split(',')
    $Destination = Join-Path $TestDrive $Selection
    $Stage = & $Build -Destination $Destination -Plugin $Plugins
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($StageRoot, $Selection, $Hooks)
      $ErrorActionPreference = 'Stop'
      Set-Location ([IO.Path]::GetTempPath())
      $env:HTTPS_PROXY = 'http://127.0.0.1:1'
      $env:NO_PROXY = '127.0.0.1'
      Import-Module $Hooks
      $Global:DumplingsStorage = [hashtable]::Synchronized(@{})
      $Context = @{
        Storage = $Global:DumplingsStorage; TaskName = 'Offline.Test'; InvocationError = $null
        Task = [pscustomobject]@{ Config = @{ WinGetIdentifier = 'Offline.Test' }; CurrentState = @{ Version = '1.0'; Installer = @(); Locale = @() }; Logs = @() }
        TaskStates = @{ 'Offline.Test' = 'Succeeded' }; OutputPath = $StageRoot; StopReason = 'Completed'
      }
      Import-Module "$StageRoot/PluginLayout.psm1"
      $Layout = Read-DumplingsPluginStore -Path $StageRoot
      $Plan = Get-DumplingsModuleHookPlan -ModuleDirectory @($Layout.Order | ForEach-Object { $Layout.Plugins[$_].Directory })
      foreach ($Phase in 'RunnerStarting', 'TaskCompleted', 'BeforeForcedWorkerStop', 'RunnerStopping') {
        if ($Plan.Hooks[$Phase].Count -ne 1) { throw "Wrong messaging hook count for $Phase." }
      }
      try {
        Invoke-DumplingsModuleHook -Name RunnerStarting -Plan $Plan -Context $Context
        $Runtime = $Context.Storage['__DumplingsMessageQueueRuntime']
        1..2 | ForEach-Object {
          & "$StageRoot/Import-Plugins.ps1"
          Invoke-DumplingsModuleHook -Name RunnerStarting -Plan $Plan -Context $Context
        }
        if (-not [object]::ReferenceEquals($Runtime, $Context.Storage['__DumplingsMessageQueueRuntime'])) {
          throw 'Repeated startup registered a second queue runtime.'
        }
        $Types = [AppDomain]::CurrentDomain.GetAssemblies().Where({ $_.GetType('Dumplings.Messaging.MessageQueueBroker', $false) })
        if ($Types.Count -ne 1 -or @(Get-Module MessageQueue -All).Count -ne 1) { throw 'Duplicate queue implementation.' }

        $TextPath = Join-Path $StageRoot 'Plugins/Content.Text/Libraries/Data/Text.psm1'
        if ((Get-Command ConvertTo-MarkdownEscapedText).Module.Path -ne $TextPath) { throw 'The declared text dependency was not loaded.' }
        $TaskMessage = ConvertTo-PackageTaskMessage -Task $Context.Task
        if ($TaskMessage -notmatch '\*\*Version:\*\* 1\\\.0') { throw "Unexpected task message: $TaskMessage" }
        $Telegram = 'Messaging.Telegram' -in $Selection.Split(',')
        $Matrix = 'Messaging.Matrix' -in $Selection.Split(',')
        foreach ($Transport in 'Telegram', 'Matrix') {
          $Selected = "Messaging.$Transport" -in $Selection.Split(',')
          if ([bool](Get-Command "Send-${Transport}Message" -ErrorAction Ignore) -ne $Selected -or
            [bool](Get-Module -Name $Transport -All) -ne $Selected) { throw "Wrong exposure for $Transport." }
          $QueueCommand = @(Get-Command "Send-Queued${Transport}Message" -All -ListImported)
          if ($QueueCommand.Count -ne 1 -or $QueueCommand[0].Module.Path -ne "$StageRoot/Plugins/Messaging.Core/Libraries/Messaging/MessageQueue.psm1".Replace('/', [IO.Path]::DirectorySeparatorChar)) {
            throw "The message queue is not the sole owner of the queued $Transport API."
          }
        }
        if ($Telegram) {
          if (('a.b' | ConvertTo-TelegramEscapedText) -cne 'a\.b') { throw 'Unexpected Telegram escaping.' }
          # An empty desired state and a new session perform no Telegram HTTP requests.
          $Ticket = Send-QueuedTelegramMessage -Message '' -SessionKey 'offline' -ChatID 'fake-chat' -Token 'fake-token'
          $null = $Ticket | Wait-MessageQueueRequest -TimeoutSeconds 10
        }
        if ($Matrix) {
          $HtmlPath = Join-Path $StageRoot 'Plugins/Content.Html/Libraries/Data/HTML.psm1'
          foreach ($Name in 'Convert-MarkdownToHtml', 'Get-TextContent') {
            if ((Get-Command $Name).Module.Path -ne $HtmlPath) { throw "The declared HTML dependency did not supply $Name." }
          }
          $Content = ConvertTo-MatrixMessageContent -Message '**offline**' -Format Markdown
          if ($Content.formatted_body -notlike '*<strong>offline</strong>*' -or $Content.body.Trim() -cne 'offline') {
            throw "Wrong Matrix formatting: $($Content | ConvertTo-Json -Compress)"
          }
          # A loopback fixture answers the mandatory encryption-state GET. No writes are made.
          $Listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
          $Listener.Start()
          $Client = $null
          try {
            $Pending = $Listener.AcceptTcpClientAsync()
            $Ticket = Send-QueuedMatrixMessage -Message '' -SessionKey 'offline' -RoomID '!offline:invalid' -Token 'fake-token' `
              -HomeServer "http://127.0.0.1:$($Listener.LocalEndpoint.Port)"
            $Client = $Pending.WaitAsync([timespan]::FromSeconds(10)).GetAwaiter().GetResult()
            $Stream = $Client.GetStream()
            $Stream.ReadTimeout = 5000
            $Reader = [IO.StreamReader]::new($Stream)
            if ($Reader.ReadLine() -notlike 'GET */state/m.room.encryption HTTP/*') { throw 'Expected only the Matrix encryption probe.' }
            while ($Reader.ReadLine()) {}
            $Body = '{"errcode":"M_NOT_FOUND"}'
            $Response = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 404 Not Found`r`nContent-Type: application/json`r`nContent-Length: $($Body.Length)`r`nConnection: close`r`n`r`n$Body")
            $Stream.Write($Response)
            $null = $Ticket | Wait-MessageQueueRequest -TimeoutSeconds 10
            if ($Listener.Pending()) { throw 'The empty Matrix session attempted another request.' }
          } finally {
            if ($Client) { $Client.Dispose() }
            $Listener.Stop()
          }
        }
        if ($Runtime.Workers.Count -ne ([int]$Telegram + [int]$Matrix)) { throw 'Wrong active target worker count.' }
        Invoke-DumplingsModuleHook -Name TaskCompleted -Plan $Plan -Context $Context
        Invoke-DumplingsModuleHook -Name BeforeForcedWorkerStop -Plan $Plan -Context $Context
        if ($Runtime.Broker.IsAccepting -or $Runtime.Stopped) { throw 'Forced-stop hook did more or less than stopping acceptance.' }
        if (Get-Module -Name PackageModule, InstallerParsers, Playwright, WebDriver -All) { throw 'An unrelated capability was imported.' }
      } finally {
        1..2 | ForEach-Object { Invoke-DumplingsModuleHook -Name RunnerStopping -Plan $Plan -Context $Context }
      }
      if ($Context.Storage.Contains('__DumplingsMessageQueueRuntime') -or $Runtime.Workers.Count) { throw 'Runner shutdown did not drain and remove the runtime.' }
      $Report = Get-Content -Raw -LiteralPath "$StageRoot/Status/status.json" | ConvertFrom-Json
      if ($Report.tasks[0].version -ne '1.0' -or $Report.summary.succeeded -ne 1) { throw 'Status reporting failed.' }
      'Standalone messaging verified'
    } -args $Stage.FullName, $Selection, $HookModule
    $LASTEXITCODE | Should -Be 0
    $Output | Should -Contain 'Standalone messaging verified'
  }
}
