#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Runner defaults are set only in short-lived smoke-test child processes.')]
param()

Describe 'Relocated utility plugins' {
  BeforeAll {
    $build = Join-Path $PSScriptRoot '../../Utilities/Testing/New-DumplingsPluginStage.ps1'

    function Invoke-UtilityStaging ([string]$Name, [string[]]$Plugins) {
      $assembled = & $build -Destination (Join-Path $TestDrive "$Name assembled") -Plugin $Plugins
      $relocated = Join-Path $TestDrive "$Name relocated"
      Move-Item -LiteralPath $assembled.FullName -Destination $relocated
      $relocated
    }

    function Invoke-UtilityStage ([string]$Stage, [scriptblock]$Check) {
      Push-Location -LiteralPath $TestDrive
      try {
        $output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command $Check -args $Stage, $TestDrive 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
        $output | Should -Be 'verified'
      } finally {
        Pop-Location
      }
    }
  }

  It 'stages conversion, object, schema, protobuf, version and format utilities without PackageModule' {
    $stage = Invoke-UtilityStaging 'data' Data.Conversion, Data.Object, Data.ProtocolBuffers, Data.Versioning, Data.YamlSchema, Content.Format
    Invoke-UtilityStage $stage {
      param($Stage, $Work)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1"
      $copy = Copy-Object ([ordered]@{ A = @(@{ X = 1 }); B = @() })
      if (-not (Test-ObjectValueEqual $copy @{ A = @(@{ X = 1 }); B = @() })) { throw 'Structured conversion lost an array or dictionary.' }
      if ((Get-Command Copy-Object).Module.Path -notlike "$Stage*Data.Conversion*" -or (ConvertFrom-UnixTimeSeconds 1).Second -ne 1) {
        throw 'The staged conversion module does not own its public commands.'
      }
      if (([ChunkVersion]'2.10').CompareTo([ChunkVersion]'2.9') -le 0 -or ([WinGetVersion]'1.0').GetType().FullName -cne 'Dumplings.Versioning.WinGetVersion') {
        throw 'The legacy version types were not registered correctly.'
      }
      $iniPath = Join-Path $Work 'settings.ini'
      [IO.File]::WriteAllText($iniPath, "[Product]`nVersion=2.10")
      if ((ConvertFrom-Ini -Path $iniPath -MaximumBytes 100).Product.Version -cne '2.10') { throw 'Bounded INI reading failed.' }
      if ((ConvertFrom-Xml '<root><name>fixture</name></root>').root.name -cne 'fixture') { throw 'XML conversion failed.' }
      $message = ConvertFrom-ProtoBuf -Content ([byte[]](0x08, 42, 0x12, 2, 65, 66))
      if ($message['1'] -ne 42 -or $message['2'] -cne 'AB') { throw 'Protobuf field decoding failed.' }
      $schema = @{ type = 'object'; required = @('Version'); properties = @{ Version = @{ type = 'string' } } }
      if (-not (Test-YamlObject -InputObject @{ Version = '2.10' } -Schema $schema) -or
        (Test-YamlObject -InputObject @{ Version = 210 } -Schema $schema)) { throw 'The schema check returned an unexpected verdict.' }
      if (('-First &amp; second;' | Format-Text) -cne '- First & second.') { throw 'Release note formatting changed.' }
      if (Get-Module -All -Name PackageModule, InstallerParsers, WinGetDownload, TaskUpdate) { throw 'An unrelated module loaded.' }
      'verified'
    }
  }

  It 'composes web parsing and installer source identities without making requests' {
    $stage = Invoke-UtilityStaging 'web' Network.Web, Network.SourceIdentity
    Invoke-UtilityStage $stage {
      param($Stage)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1"
      $base = 'https://github.com/example/project/releases/download/v1/'
      $uri = Join-Uri $base 'setup.exe'
      if ($uri -cne "${base}setup.exe" -or (Get-InstallerSourceIdentity $uri) -cne 'github.com/example/project') { throw 'URI composition or source identity changed.' }
      $json = 'callback({"version":"2.0"});' | Get-EmbeddedJson -StartsFrom 'callback(' | ConvertFrom-Json
      if ($json.version -cne '2.0' -or !$DumplingsDefaultUserAgent) { throw 'Web parsing or user-agent initialization failed.' }
      if (Get-Module -All -Name PackageModule, GitHub, WinGetDownload, InstallerTracking) { throw 'An unrelated module loaded.' }
      'verified'
    }
  }

  It 'tracks local fixture bytes and observes signatures with the staged WinGet.Download dependency' -Skip:(-not $IsWindows) {
    $stage = Invoke-UtilityStaging 'tracking' @('Network.InstallerTracking', 'WinGet.Download')
    Import-Module "$stage/PluginLayout.psm1"
    $layout = Read-DumplingsPluginStore -Path $stage
    $layout.Plugins['Network.InstallerTracking'].Requires | Should -Contain 'Network.Web'
    $layout.Plugins.Keys | Should -Not -Contain 'Network.WinGetDownload'
    Invoke-UtilityStage $stage {
      param($Stage, $Work)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1"
      $Global:DumplingsCache = $Work
      $Global:DumplingsPreference = @{ EnableWrite = $false }
      $state = [ordered]@{ Version = $null; Installer = @([ordered]@{ InstallerUrl = 'https://example.test/setup.exe'; Architecture = 'x64' }) }
      $task = [pscustomobject]@{
        CurrentState = $state; LastState = @{}; Status = @(); InstallerFiles = @{}; InstallerSignatureRecords = [ordered]@{}
        InstallerSignatureFiles = @{}; InstallerSignatureSources = @{}; WrittenStatePath = $null
        Logs = [Collections.Generic.List[string]]::new()
      }
      $task | Add-Member -MemberType ScriptMethod -Name Log -Value { param($Message) $this.Logs.Add([string]$Message) }
      $options = @{
        Validator = 'ETag'; RequestKey = 'offline smoke fixture'
        Probe       = { @{ StatusCode = 200; Headers = @{ ETag = '"fixture"' } } }
        Download    = {
          param($Uri, $DestinationPath)
          if ($Uri.AbsoluteUri -cne 'https://example.test/setup.exe') { throw 'Unexpected fixture URL.' }
          [IO.File]::WriteAllText($DestinationPath, '2.10')
          @{ Path = $DestinationPath; OwnsFile = $true; Response = @{ StatusCode = 200; Headers = @{ ETag = '"fixture"' } } }
        }
        ReadVersion = { param($Path) [IO.File]::ReadAllText($Path) }
      }
      $first = Get-PackageTaskInstallerUpdate -Task $task -Options $options
      if ($first.Outcome -cne 'New' -or $first.CandidateState.Version -cne '2.10' -or $first.OwnedFiles.Count -ne 1) { throw 'Tracking did not accept the verified first observation.' }
      $file = $first.OwnedFiles[0]
      if ($first.CandidateState.Installer[0].InstallerSha256 -cne (Get-FileHash -LiteralPath $file).Hash) { throw 'Tracking did not persist the verified hash.' }
      $key = Get-InstallerSignatureVariantKey -Installer $state.Installer[0]
      if (-not $task.InstallerSignatureRecords[$key].Observation.Presence) { throw "Tracking did not call the staged signature observer: $($task.Logs -join '; ')" }
      $task.LastState = $first.CandidateState
      $second = Get-PackageTaskInstallerUpdate -Task $task -Options $options
      if ($second.Outcome -cne 'Unchanged' -or $second.OwnedFiles.Count) { throw 'The accepted ETag was not reused.' }
      $header = ConvertFrom-WinGetDownloadResponseHeader -Uri 'https://example.test/setup.exe' -Result @{
        HttpStatusCode = 200; ResponseHeaders = "HTTP/1.1 302 Found`r`nLocation: /fixture`r`n`r`nHTTP/1.1 200 OK`r`nETag: fixture`r`n"
      }
      if ($header.StatusCode -ne 200 -or $header.Headers.Location -or $header.Headers.ETag[0] -cne 'fixture') { throw 'The staged downloader did not project the final response.' }
      if ((Get-Command Invoke-WinGetInstallerDownload).Module.Path -notlike "$Stage*Plugins*WinGet.Download*" -or
        (Get-Command Register-PackageTaskInstallerSignature).Module.Path -notlike "$Stage*Plugins*Network.InstallerTracking*") { throw 'The staged transport or signature command was not used.' }
      'verified'
    }
  }

  It 'prepares and completes an ordinary task with all external effects disabled' -Skip:(-not $IsWindows) {
    $stage = Invoke-UtilityStaging 'task' Task.Commands
    Invoke-UtilityStage $stage {
      param($Stage, $Work)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1"
      $Global:DumplingsPreference = @{ EnableWrite = $false; EnableMessage = $false; EnableSubmit = $false }
      $old = [ordered]@{ Version = '2.9'; Installer = @([ordered]@{ InstallerUrl = 'https://github.com/example/old/releases/download/v2/setup.exe' }) }
      $candidate = [ordered]@{ Version = '2.10'; Installer = @([ordered]@{ InstallerUrl = 'https://github.com/example/new/releases/download/v2/setup.exe' }) }
      $task = [pscustomobject]@{
        Name = 'Example.Local'; Path = $Work; Config = @{ WinGetIdentifier = 'Example.Local' }; CurrentState = $old; LastState = $old
        Status = [Collections.Generic.List[string]]::new(); Logs = [Collections.Generic.List[string]]::new(); MessageEnabled = $false
      }
      $update = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate 6>$null
      if ($update.Outcome -cne 'Updated' -or 'Changed' -notin $update.StatusFlags -or $update.Warnings.Count -ne 1 -or $task.CurrentState.Version -cne '2.9') {
        throw 'The staged decision did not compare versions and source identities without adopting the candidate.'
      }
      Complete-DumplingsTaskUpdate -Context $task -Update $update 6>$null
      $logCount = $task.Logs.Count
      Complete-DumplingsTaskUpdate -Context $task -Update $update
      Write-DumplingsTaskLog -Context $task -Message 'local smoke' 6>$null
      if (-not $update.Completed -or $task.CurrentState.Version -cne '2.10' -or $task.Logs.Count -ne ($logCount + 1) -or
        (Test-Path -LiteralPath (Join-Path $Work 'State.yaml'))) { throw 'Task completion did not respect effect gates or idempotence.' }
      if (Get-Module -All -Name PackageModule, TaskBase, InstallerParsers, WinGetSubmission) { throw 'An unrelated module loaded.' }
      'verified'
    }
  }
}
