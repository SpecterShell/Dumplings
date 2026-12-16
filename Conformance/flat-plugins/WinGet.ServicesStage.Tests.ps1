#Requires -Version 7.6

Describe 'Standalone WinGet services' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Get-Item "$PSScriptRoot/../..").FullName
    . "$Repo/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
    $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/WinGet build" -Plugin WinGet.Publication, WinGet.Repository.Local, WinGet.Authoring, WinGet.Inventory -IncludeCore
    $Stage = Join-Path $TestDrive 'relocated WinGet services'
    [IO.Directory]::Move($Built.FullName, $Stage)
  }

  It 'binds service exports, updates a cached installer, and writes a dry publication from a local repository' {
    $Burn = Resolve-DumplingsTestFixturePath -RelativePath 'Installers/Burn/Python.Python.3.14/3.14.6/python-3.14.6-amd64.exe'
    Push-Location $TestDrive
    try {
      $Output = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
        param($Stage, $Work, $Burn)
        $ErrorActionPreference = 'Stop'
        Import-Module "$Stage/PluginLayout.psm1"
        $null = & "$Stage/Import-Plugins.ps1" -Runtime
        foreach ($Id in 'WinGet.Repository', 'WinGet.Manifest', 'WinGet.Authoring', 'WinGet.Update', 'WinGet.Download', 'WinGet.Analysis', 'WinGet.Inventory') {
          $null = New-DumplingsPluginServiceDefinition "$Stage" $Id
        }
        foreach ($Owner in @{ 'Copy-Object' = 'Data.Conversion'; 'Test-YamlObject' = 'Data.YamlSchema'; 'Get-WebResponseHeader' = 'Network.Web'; 'ConvertTo-WinGetNormalizedNameAndPublisher' = 'WinGet.Manifest' }.GetEnumerator()) {
          $ExpectedRoot = Join-Path $Stage "Plugins/$($Owner.Value)"
          if ([IO.Path]::GetRelativePath($ExpectedRoot, (Get-Command $Owner.Key).Module.Path) -like '..*') {
            throw "Incorrect owner for $($Owner.Key)."
          }
        }
        $Updater = Get-Module WinGetManifestUpdate
        & $Updater {
          param($Burn)
          foreach ($Name in 'Get-BurnInfo', 'Get-MSIXInfo', 'Get-InstallShieldInfo', 'Get-DotNetInstallerNestedMsiSelection') {
            if (-not (Test-Path "Function:script:$Name")) { throw "No direct updater parser binding for $Name." }
          }
          $Direct = Get-BurnInfo -Path $Burn
          if ($Direct.InstallerType -ne 'burn' -or !$Direct.ProductCode) { throw 'The direct updater Burn parser did not return bundle metadata.' }
        } $Burn

        $Identifier = 'Contoso.Staged'
        $Url = 'https://download.example.test/stage.exe'
        $Locale = [ordered]@{ PackageLocale = 'en-US'; Publisher = 'Contoso'; PackageName = 'Stage'; License = 'MIT'; ShortDescription = 'Offline stage test.' }
        $Installer = [ordered]@{ Architecture = 'x64'; InstallerType = 'portable'; InstallerUrl = $Url; InstallerSha256 = 'A' * 64 }
        $Repo = Join-Path $Work 'local repo/manifests'
        foreach ($Version in '1.9.0', '1.10.0') {
          $Model = New-WinGetManifest -PackageIdentifier $Identifier -PackageVersion $Version -DefaultLocalization $Locale -Installer $Installer
          $LocalPath = Get-WinGetLocalPackagePath -PackageIdentifier $Identifier -PackageVersion $Version -RootPath $Repo
          Save-WinGetManifest -Manifest $Model -Path $LocalPath
        }
        if ((Get-WinGetLocalPackageVersion -PackageIdentifier $Identifier -RootPath $Repo) -join ',' -cne '1.9.0,1.10.0') {
          throw 'The local repository did not sort WinGet versions correctly.'
        }

        function global:Invoke-WebRequest { throw 'Unexpected HTTP request in offline service test.' }
        function global:Invoke-RestMethod { throw 'Unexpected REST request in offline service test.' }
        $Cached = Join-Path $Work 'installer fixture.bin'
        [IO.File]::WriteAllBytes($Cached, [byte[]](0, 4, 5, 6))
        $Hash = (Get-FileHash -LiteralPath $Cached).Hash
        $Entry = [ordered]@{ InstallerUrl = $Url; ReleaseDate = '2026-01-01' }
        $Task = [pscustomobject]@{
          Name           = $Identifier
          Config         = @{ WinGetIdentifier = $Identifier }
          CurrentState   = @{ Version = '1.11.0'; Installer = @($Entry); Locale = @() }
          InstallerFiles = @{ $Url = $Cached }
        }
        $Logger = { param($Message, $Level) }
        $Updated = Update-WinGetManifest $Model -PackageVersion '1.11.0' -InstallerEntries $Entry -InstallerFiles $Task.InstallerFiles -SkipInstallerAnalysis -Logger $Logger
        if ($Updated.Installers[0].InstallerSha256 -cne $Hash -or $Model.Installers[0].InstallerSha256 -cne ('A' * 64)) { throw 'The updater did not produce a detached manifest with the cached hash.' }
        $Runtime = Start-DumplingsPluginRuntime -Plugin @(New-WinGetLocalRepositoryDefinition -Id 'local-read' -Path (Split-Path -Parent $Repo) -ManifestPath 'manifests')
        try {
          $Reader = $Runtime.Registry.Resolve('winget.repository.read', 'local-read')
          $FakeWriter = [pscustomobject]@{}
          $FakeWriter | Add-Member ScriptMethod GetDescriptor { @{ Kind = 'GitHub'; Owner = 'offline-origin'; Repository = 'winget-pkgs'; ManifestPath = 'manifests' } }
          $FakeWriter | Add-Member ScriptMethod GetIdentity { @{ Kind = 'GitHub'; Owner = 'offline-origin'; Repository = 'winget-pkgs'; RepositoryId = 1; ManifestPath = 'manifests' } }
          $FakeWriter | Add-Member ScriptMethod GetHead { param($Ref) @{ Sha = '1' * 40; TreeSha = '2' * 40 } }
          $Pub = [pscustomobject]@{ Id = 'local-dry'; Reader = $Reader; Writer = $FakeWriter; PullRequest = $null; Config = @{ Mode = 'Commit'; Branch = 'master' } }
          $OutputPath = Join-Path $Work "output/WinGet/$Identifier/1.11.0"
          $Res = Invoke-WinGetManifestPublication -Publication $Pub -Task $Task -Dry -OutputPath $OutputPath -SkipInstallerAnalysis -Logger $Logger
          $Written = Read-WinGetManifest -Path $OutputPath
          if ($Res.Status -cne 'Planned' -or $Written.Installers[0].InstallerSha256 -cne $Hash -or !(Test-Path -LiteralPath $Cached)) {
            throw 'Dry publication did not preserve the cache or write the expected installer hash.'
          }
        } finally { $Runtime.Dispose() }
        if (Get-Module PackageModule, InstallerParsers, WinGetSubmission) { throw 'Unexpected legacy bootstrap.' }
        'verified: WinGet services'
      } -args $Stage, $TestDrive, $Burn 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output | Should -Contain 'verified: WinGet services'
    } finally {
      Pop-Location
    }
  }

  It 'downloads and decodes response evidence from a loopback server in a download-only stage' {
    $DownloadStage = Join-Path $TestDrive 'download only'
    $null = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination $DownloadStage -Plugin WinGet.Download
    Push-Location $TestDrive
    try {
      $Output = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
        param($Stage, $Work)
        $ErrorActionPreference = 'Stop'
        $null = & "$Stage/Import-Plugins.ps1"
        $Listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $Listener.Start()
        $Port = $Listener.LocalEndpoint.Port
        $Server = Start-ThreadJob -ArgumentList $Listener -ScriptBlock {
          param($Listener)
          $ErrorActionPreference = 'Stop'
          $Client = $Listener.AcceptTcpClientAsync().WaitAsync([timespan]::FromSeconds(15)).GetAwaiter().GetResult()
          try {
            $Stream = $Client.GetStream()
            $Stream.ReadTimeout = 5000
            $Reader = [IO.StreamReader]::new($Stream)
            try {
              do { $Line = $Reader.ReadLine() } while ($Line)
              $Response = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: 4`r`nX-Stage: offline`r`nConnection: close`r`n`r`n")
              $Stream.Write($Response)
              $Stream.Write([byte[]](0, 4, 5, 6))
            } finally { $Reader.Dispose() }
          } finally { $Client.Dispose() }
        }
        try {
          $Uri = [uri]"http://127.0.0.1:$Port/example.exe"
          $Destination = Join-Path $Work 'loopback installer'
          $Result = Invoke-WinGetWinINetDownload -Uri $Uri -DestinationPath $Destination -UserAgent 'WinGetStageTest/1' -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5 -MaximumRetryCount 0
          $Header = ConvertFrom-WinGetDownloadResponseHeader -Result $Result -Uri $Uri
          if ($Header.StatusCode -ne 200 -or $Header.Headers['X-Stage'] -cne 'offline' -or [Convert]::ToHexString([IO.File]::ReadAllBytes($Destination)) -cne '00040506') {
            throw 'The staged WinINet download did not return the expected response.'
          }
          $null = Receive-Job -Job $Server -Wait
          if ($Server.State -ne 'Completed' -or (Get-Module PackageModule)) { throw 'Unexpected standalone download host state.' }
          'verified: loopback download'
        } finally {
          $Listener.Stop()
          Remove-Job -Job $Server -Force
        }
      } -args $DownloadStage, $TestDrive 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output | Should -Contain 'verified: loopback download'
    } finally {
      Pop-Location
    }
  }
}
