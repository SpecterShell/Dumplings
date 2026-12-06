#Requires -Version 7.4
param([string]$TaskRoot = "$PSScriptRoot/../../../Tasks", [string]$BeforeRoot)

BeforeDiscovery {
  $cases = foreach ($name in 'Archi.Archi', 'Cygwin.Cygwin', 'LLVM.LLVM', 'Alibaba.Lingma', 'RARLab.WinRAR') {
    foreach ($scenario in 'New', 'Unchanged', 'Changed', 'Updated', 'Rollbacked', 'Forced') { @{ name = $name; scenario = $scenario } }
    if ($name -eq 'RARLab.WinRAR') { @{ name = $name; scenario = 'ChangedPartial' } }
  }
}

Describe 'Changed-only PR policy' -Tag Offline -ForEach @(@{ source = $TaskRoot; baseline = $BeforeRoot }) {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module PowerHTML, powershell-yaml
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    $preferences = $Global:DumplingsPreference
    $storage = $Global:DumplingsStorage
    $outputPath = $Global:DumplingsOutput
    $cachePath = $Global:DumplingsCache
    function Invoke-GitHubApi($Uri) {
      if ($Uri -ne 'https://api.github.com/repos/llvm/llvm-project/releases/latest') { throw "Unexpected GitHub request: $Uri" }
      @{ tag_name = 'llvmorg-2.0'; html_url = 'https://example.org/notes'; published_at = [datetime]'2026-01-01T00:00:00Z'; assets = @(
          @{ name = 'win64.msi'; browser_download_url = 'https://example.org/win64.msi' }
          @{ name = 'woa64.msi'; browser_download_url = 'https://example.org/woa64.msi' }
        )
      }
    }
    function Invoke-RestMethod($Uri) {
      switch ($Uri) {
        'https://mirrors.kernel.org/sourceware/cygwin/x86_64/setup.ini' { "setup-version: 2.0`n@ cygwin`nversion: 2.0" }
        'https://lingma-api.tongyi.aliyun.com/algo/api/update/win32-x64-user/stable/latest' { @{ productVersion = '2.0'; timestamp = 1700000000000; url = 'https://example.org/lingma.exe' } }
        'https://discourse.llvm.org/c/announce/46.json' { @{ topic_list = @{ topics = @(@{ title = 'LLVM 2.0'; slug = 'release'; id = 10 }) } } }
        'https://discourse.llvm.org/t/release/10.json' { @{ post_stream = @{ posts = @(@{ cooked = '<h1>Changes</h1><p>Release notes.</p>' }) } } }
        default { throw "Unexpected REST request: $Uri" }
      }
    }
    function Invoke-WebRequest($Uri) {
      switch ($Uri) {
        'https://www.archimatetool.com/download/' { @{ Links = @(@{ href = 'archi-2.0.exe' }, @{ href = 'archi-2.0.zip' }) } }
        'https://www.archimatetool.com/version-history/' { '<h4>2.0 January 1 2026</h4><p>Release notes.</p>' }
        'https://help.aliyun.com/zh/lingma/qoder-cn-update-log' { '<main><h2>2.0</h2><p>2026-01-01</p><p>Release notes.</p></main>' }
        'https://www.rarlab.com/download.htm' {
          @{ Links = @(@{ href = '/winrar-x64-20.exe'; outerHTML = 'WinRAR 2.0' }; foreach ($i in 1..$translationCount) { @{ href = "/winrar-x64-20lang${i}.exe" } }) }
        }
        'https://www.win-rar.com/whatsnew.html' { '<h2>Version 2.0</h2><pre>Release notes.</pre>' }
        default { throw "Unexpected web request: $Uri" }
      }
    }
    function Get-TempFile($Uri) { $fixtureFile }
    function Read-ProductVersionFromExe { process { '2.0' } }
    function Invoke-TaskScript($this, $path) {
      if ($Legacy) { & $path }
      else { & $path -Context $this }
    }
    function Get-Observation($tree, $prior, $force, [switch]$Legacy) {
      $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
      $path = Join-Path $dir Script.ps1
      Copy-Item -LiteralPath "$tree/$name/Script.ps1" -Destination $path
      if ($prior) { $prior | ConvertTo-Yaml -OutFile (Join-Path $dir State.yaml) }
      $Global:DumplingsPreference = @{ Dry = $true; Force = $force; EnableWrite = $true; EnableMessage = $true; EnableSubmit = $true }
      if ($writer) {
        $Global:DumplingsPreference += @{ LocalRepoPath = $reference; WinGetOriginRepoOwner = 'offline'; SkipInstallerAnalysis = $true }
        $Global:DumplingsOutput = $Global:DumplingsCache = $dir
      }
      $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
      $queue = [Collections.Generic.List[string]]::new()
      $submits = [Collections.Generic.List[object]]::new()
      $printed = [Collections.Generic.List[string]]::new()
      $settings = Get-Content "$root/Tasks/$name/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
      $properties = @{ Name = $name; Path = $dir; Config = $settings }
      $task = if ($Legacy) { [PackageTask]::new($properties) }
      else { New-DumplingsPackageTaskContext -Properties $properties }
      try {
        Invoke-TaskScript $task $path
        $wrote = @(Get-ChildItem -LiteralPath $dir -Filter 'Log_*.yaml').Count -eq 1
        $manifests = [ordered]@{}
        if (Test-Path -LiteralPath "$dir/WinGet") {
          foreach ($file in Get-ChildItem "$dir/WinGet" -Recurse -File | Sort-Object Name) {
            $manifests[[IO.Path]::GetRelativePath($dir, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
          }
        }
        if ($writer -and $manifests.Count) { $submits.Add(@{ IgnorePRCheck = [bool]$task.Config.IgnorePRCheck; State = $task.CurrentState }) }
        [ordered]@{
          State = $task.CurrentState; Prior = $task.LastState; Flags = $task.Status -join '|'; Logs = @($task.Logs)
          Written       = if ($wrote) { Get-Content "$dir/State.yaml" -Raw | ConvertFrom-Yaml -Ordered }
          Printed = $printed.ToArray(); Queue = $queue.ToArray(); Submit = $submits.ToArray(); Follow = $task.MessageEnabled
          IgnorePRCheck = [bool]$task.Config.IgnorePRCheck
          Manifests     = $manifests
        }
      } finally {
        if ($Legacy) { $task.Dispose() }
        else { $task.ArtifactOwner.Dispose() }
      }
    }
  }
  AfterAll {
    $Global:DumplingsPreference = $preferences; $Global:DumplingsStorage = $storage
    $Global:DumplingsOutput = $outputPath; $Global:DumplingsCache = $cachePath
  }
  It '<name> <scenario>' -ForEach $cases {
    $fixtureFile = Join-Path $TestDrive 'fixture-does-not-exist.exe'
    $translationCount = if ($scenario -eq 'ChangedPartial') { 13 } else { 14 }
    $writer = $name -eq 'Cygwin.Cygwin' -and $scenario -in 'Updated', 'Changed'
    if ($writer) {
      $reference = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
      $template = (Get-Content "$root/Conformance/task-state/explicit-state.v1.json" -Raw | ConvertFrom-Json -AsHashtable).referenceManifest
      $template.PackageIdentifier = $name
      $template.PackageVersion = $scenario -eq 'Changed' ? '2.0' : '1.0'
      $x86 = Copy-Object $template.Installers[0]
      $x86.Architecture = 'x86'
      $x86.InstallerUrl = 'https://example.invalid/x86.exe'
      $template.Installers += $x86
      $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $name -PackageVersion $template.PackageVersion -RootPath "$reference/manifests"
      $null = New-Item -ItemType Directory $leaf -Force
      $template | ConvertTo-Yaml -OutFile "$leaf/$name.yaml"
      Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
      Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Unexpected reference repository lookup' }
      Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
        [IO.File]::WriteAllText($DestinationPath, [string]$Uri)
        @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = 'Last-Modified: Tue, 01 Dec 2026 06:45:00 GMT' }
      }
      Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { @{ Headers = @{ 'Last-Modified' = 'Tue, 01 Dec 2026 06:45:00 GMT' } } }
      Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    }
    Mock Write-Host -ModuleName Logging {}
    Mock Show-Markdown { $printed.Add([string]$InputObject) }
    Mock Show-Markdown -ModuleName TaskEffects { $printed.Add([string]$InputObject) }
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {}
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects { $queue.Add($Message); @{ State = 'Queued' } }
    if (!$writer) {
      Mock Send-WinGetManifest -ModuleName TaskEffects {
        $submits.Add(@{ IgnorePRCheck = [bool]$Task.Config.IgnorePRCheck; State = (Copy-Object $Task.CurrentState) })
      }
    }
    # Obtain the actual URLs from discovery; use them in the unchanged and version-only comparisons.
    $state = (Get-Observation -tree $source -prior $null -force $false).State
    $state.Version | Should -BeExactly '2.0'
    $prior = Copy-Object $state
    switch ($scenario) {
      New { $prior = $null }
      Updated { $prior.Version = '1.0' }
      Rollbacked { $prior.Version = '3.0' }
      { $_ -in 'Changed', 'ChangedPartial' } { $prior.Installer[0].InstallerUrl = 'https://example.org/prior.exe' }
    }
    $after = Get-Observation -tree $source -prior $prior -force ($scenario -eq 'Forced')
    if ($baseline) {
      $before = Get-Observation -tree $baseline -prior $prior -force ($scenario -eq 'Forced') -Legacy
      foreach ($key in $before.Keys) { (Test-ObjectValueEqual $before[$key] $after[$key]) | Should -BeTrue -Because "$name/$scenario must preserve $key" }
    }
    $changedOnly = $scenario -in 'Changed', 'ChangedPartial'
    $after.IgnorePRCheck | Should -Be $changedOnly
    $after.Follow | Should -Be ($changedOnly -or $scenario -in 'Updated', 'Forced')
    $after.Submit.Count | Should -Be ([int]($scenario -in 'Updated', 'Forced' -or ($scenario -eq 'Changed' -and $name -ne 'Alibaba.Lingma')))
    [bool]$after.Written | Should -Be ($scenario -notin 'Unchanged', 'Rollbacked')
    $after.Printed.Count | Should -Be ([int]($scenario -notin 'Unchanged', 'Rollbacked'))
    if ($after.Written -and $name -ne 'Cygwin.Cygwin') {
      ($after.Written.Locale | Where-Object Key -eq 'ReleaseNotes').Value | Should -Match 'Release notes'
    }
    if ($scenario -eq 'ChangedPartial') { $after.Logs -join ' ' | Should -Match 'Only 14 installer' }
    if ($after.Submit.Count) { $after.Submit[0].IgnorePRCheck | Should -Be $changedOnly }
    if ($writer) {
      $after.Manifests.Count | Should -Be 3
      $after.Logs | Should -Contain 'Running in dry mode. Exiting...'
    }
  }
}
