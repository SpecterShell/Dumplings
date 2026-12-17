#Requires -Version 7.6
param (
  [string]$Baseline,
  [string]$EvidencePath
)

$Tasks = @(
  'BtbN.FFmpeg', 'Defisym.FFmpeg', 'Mozilla.Firefox', 'Mozilla.Firefox.DeveloperEdition',
  'Mozilla.Firefox.ESR', 'Mozilla.Thunderbird', 'Mozilla.Thunderbird.ESR'
) | ForEach-Object { @{ Name = $_; Baseline = $Baseline; EvidencePath = $EvidencePath } }

Describe 'Custom fanout offline dry replay' -Tag Offline {
  BeforeAll {
    $ErrorActionPreference = 'Stop'
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module powershell-yaml -Global
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    Import-Module "$root/Core/Libraries/Synchronization.psm1" -Global
    Import-Module "$root/Core/Libraries/Execution.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    $savedPreference = Get-Variable DumplingsPreference -Scope Global -ErrorAction Ignore
    $savedStorage = Get-Variable DumplingsStorage -Scope Global -ErrorAction Ignore
    $oldPreference = $savedPreference.Value
    $oldStorage = $savedStorage.Value
    $firefoxLocales = 'en-US ach af an ar ast az be bg bn br bs ca-valencia ca cak cs cy da de dsb el en-CA en-GB eo es-AR es-CL es-ES es-MX et eu fa ff fi fr fur fy-NL ga-IE gd gl gn gu-IN he hi-IN hr hsb hu hy-AM ia id is it ja ka kab kk km kn ko lij lt lv mk mr ms my nb-NO ne-NP nl nn-NO oc pa-IN pl pt-BR pt-PT rm ro ru sc sco si sk sl son sq sr sv-SE szl ta te tg th tl tr trs uk ur uz vi xh zh-CN zh-TW multi' -split ' '
    $thunderbirdLocales = 'en-US af ar ast be bg br ca cak cs cy da de dsb el en-CA en-GB es-AR es-ES es-MX et eu fi fr fy-NL ga-IE gd gl he hr hsb hu hy-AM id is it ja ka kab kk ko lt lv ms nb-NO nl nn-NO pa-IN pl pt-BR pt-PT rm ro ru sk sl sq sr sv-SE th tr uk uz vi zh-CN zh-TW multi' -split ' '

    Mock Write-Host -ModuleName Logging {}
    Mock Out-Host {}
    Mock Show-Markdown -ModuleName TaskEffects { Add-Observation 'Print' $InputObject }
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {
      Add-Observation 'Write'
    }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      Add-Observation 'Queue' @{ Key = $QueueKey; Session = $SessionKey; Text = $Message }
      [pscustomobject]@{ State = 'Pending' }
    }
    $savedPubProvider = Get-DumplingsTaskDeliveryProvider -Kind 'Publication'
    $stubPub = [pscustomobject]@{ Id = 'offline-pub'; ManifestPath = 'manifests'; Config = @{ Mode = 'Commit'; Branch = 'master' }; Reader = $null; Writer = $null; PullRequest = $null }
    Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers @{
      SelectPublications     = { param($Pubs, $Cfg) @($Pubs) }
      InvokePublication      = {
        param($Pub, $Task, $Dry, $OutPath, $Skip, $Logger, $IsRec)
        Add-Observation 'Submit' (Copy-Object $Task.CurrentState) -Identifier $Task.Config.WinGetIdentifier
        if (-not $Legacy) {
          $policyVal = if ($Task.Config -is [Collections.IDictionary] -and ([Collections.IDictionary]$Task.Config).Contains('WinGetInstallerAcquisitionPolicy')) {
            [string]$Task.Config['WinGetInstallerAcquisitionPolicy']
          } else { $null }
          $submitPolicies[$Task.Config.WinGetIdentifier] = $policyVal
        }
        if ($scenario -eq 'submit-failure' -and $trace.Where({ $_.Kind -eq 'Submit' }).Count -eq 2) {
          throw 'Injected submission failure'
        }
        if ($Legacy) { $Task.Log('Offline manifest transport boundary', 'Info') }
        else { Write-DumplingsTaskLog -Context $Task -Message 'Offline manifest transport boundary' -Level Info }
        [ordered]@{ Status = 'Planned'; TargetId = $Pub.Id }
      }
      SaveReceipt            = {}
      ResumePublicationPlan  = {}
      GetDestinationClaimKey = { param($K, $O, $R, $Id, $M, $P, $Mo, $B) "$P" }
    }

    function Add-Observation($Kind, $Detail, [string]$Identifier = $task.Config.WinGetIdentifier) {
      $trace.Add([ordered]@{ Kind = $Kind; Identifier = $Identifier; FollowLog = $task.MessageEnabled; Detail = $Detail })
    }

    function Invoke-FixtureTask($this, $Path) {
      function Invoke-RestMethod($Uri) {
        switch -Regex ($Uri) {
          '/firefox_versions\.json$' {
            return @{ LATEST_FIREFOX_VERSION = '150.0'; FIREFOX_DEVEDITION = '151.0b2'; FIREFOX_ESR = '140.9esr' }
          }
          '/thunderbird_versions\.json$' {
            return @{ LATEST_THUNDERBIRD_VERSION = '150.0'; THUNDERBIRD_ESR = '140.9esr'; THUNDERBIRD_ESR_NEXT = '148.1esr' }
          }
          '/SHA256SUMS$' {
            $version = ($Uri -split '/')[-2]
            return $(foreach ($arch in 'win32', 'win64', 'win64-aarch64') {
                foreach ($locale in $localesForFixture) {
                  "$('A' * 64)  $arch/$locale/$product Setup $version.exe"
                }
              }) -join "`n"
          }
          '/(firefox|thunderbird)\.json$' {
            if ($scenario -eq 'metadata-failure') { throw 'Injected release metadata failure' }
            return @{ releases = @{ "$($product.ToLower())-$OriginalVersion" = @{ date = '2026-01-31' } } }
          }
          default { throw "Unexpected REST fixture request: $Uri" }
        }
      }
      function Invoke-WebRequest($Uri) {
        if ($Uri -notlike 'https://www.firefox.com/*/releasenotes/') { throw "Unexpected release notes request: $Uri" }
        return '<root><div class="fl-c-release-notes-content">Fixture notes</div></root>'
      }
      function curl { return '<root><section><div class="release-notes-container">Fixture notes</div></section></root>' }
      function ConvertFrom-Html { process { [xml]$_ } }
      function Get-TextContent { process { foreach ($node in $_) { if ($node) { $node.InnerText } } } }
      function Format-Text { process { $_ } }
      function Invoke-GitHubApi($Uri) {
        if ($Uri -notmatch '/(FFmpeg-Builds|FFmpeg-Builds-Win32)/releases$') { throw "Unexpected GitHub fixture request: $Uri" }
        $assets = foreach ($license in 'gpl', 'lgpl') {
          foreach ($shared in '', '-shared') {
            foreach ($branch in 'N-123-abc', 'n8.1', 'n9.1', 'n7.1') {
              foreach ($arch in 'win64', 'winarm64', 'win32') {
                if ($arch -eq 'win32' -and $branch -ne 'n7.1') { continue }
                $file = "ffmpeg-$branch-$arch-$license$shared.zip"
                @{ name = $file; browser_download_url = "https://example.test/$file" }
              }
            }
          }
        }
        , @(@{ tag_name = 'autobuild-2026-01-31'; published_at = [datetime]::new(2026, 2, 1, 0, 0, 0, [DateTimeKind]::Utc); html_url = 'https://example.test/release'; assets = $assets })
      }
      function Get-Date([switch]$AsUTC, $Format) {
        process {
          if ($Format) { return ([datetime]$_).ToString($Format) }
          return [datetime]'2026-02-01'
        }
      }
      function Show-Markdown { process { Add-Observation 'Print' $_ } }
      function Start-Sleep($Seconds) { Add-Observation 'Sleep' $Seconds }
      function Use-Mutex($Name, $TimeoutMilliseconds, $ScriptBlock) {
        Add-Observation 'Lock' @{ Name = $Name; Timeout = $TimeoutMilliseconds }
        if ($scenario -eq 'lock-failure' -and $Name -eq 'DumplingsSubmitLockMozilla') { throw 'Injected submit lock timeout' }
        try { & $ScriptBlock } finally { Add-Observation 'Unlock' $Name }
      }
      if ($Legacy) { & $Path }
      else { & $Path -Context $this }
    }

    function Get-Observation($Path, $Name, $Scenario, $Seed, $LocalesForFixture, [switch]$Legacy, [bool]$Dry = $false) {
      $ErrorActionPreference = 'Stop'
      $Global:DumplingsPreference = @{
        Force = $Scenario -in 'force', 'force-new'; Dry = $Dry; EnableWrite = $Scenario -ne 'disabled'
        EnableMessage = $Scenario -ne 'disabled'; EnableSubmit = $Scenario -ne 'disabled'
      }
      $Global:DumplingsStorage = @{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      }
      $Global:DumplingsSessionStorage = [ordered]@{
        ClaimNamespaces = [Collections.Concurrent.ConcurrentDictionary[string, Collections.Concurrent.ConcurrentDictionary[string, string]]]::new([StringComparer]::Ordinal)
      }
      if ($Scenario -eq 'publisher-denied') {
        $null = Request-DumplingsClaim -Namespace 'task.mozilla' -Key 'write-slot' -Owner 'Other'
      }
      $dir = New-Item (Join-Path $TestDrive ([guid]::NewGuid())) -ItemType Directory
      $null = New-Item (Join-Path $dir.FullName 'Script.ps1')
      $properties = @{ Name = $Name; Path = $dir.FullName; Config = @{ WinGetIdentifier = $Name }; Services = @{ publish = @($stubPub) } }
      $task = if ($Legacy) { [PackageTask]::new($properties) }
      else { New-DumplingsPackageTaskContext -Properties $properties }
      $trace = [Collections.Generic.List[object]]::new()
      $submitPolicies = [ordered]@{}
      $product = $Name -like 'Mozilla.Thunderbird*' ? 'Thunderbird' : 'Firefox'
      if ($Scenario -notin 'new', 'force-new') {
        $task.Status.Clear()
        $task.LastState = Copy-Object $Seed
        if ($Scenario -eq 'rollback') { $task.LastState.Version = '9999.0' }
        elseif ($Scenario -notin 'unchanged', 'changed', 'force') { $task.LastState.Version = '1.0' }
        if ($Scenario -in 'changed', 'updated-changed') {
          foreach ($entry in $task.LastState.Installer) { $entry.InstallerUrl += '?old=1' }
        }
      }
      $errorText = $null
      try { Invoke-FixtureTask $task $Path } catch { $errorText = $_.Exception.GetBaseException().Message }
      finally {
        if ($Legacy) { $task.Dispose() }
        else { $task.ArtifactOwner.Dispose() }
      }
      $logPath = Join-Path $dir.FullName 'Log_1.yaml'
      $savedSnapshot = if (Test-Path -LiteralPath $logPath) { (Get-Content -LiteralPath $logPath -Raw | ConvertFrom-Yaml -Ordered).State }
      [ordered]@{
        Error = $errorText; Status = $task.Status -join '|'; Trace = $trace.ToArray()
        Identifier = $task.Config.WinGetIdentifier; FollowLog = $task.MessageEnabled
        State = $task.CurrentState; Logs = $task.Logs.ToArray()
        Claims           = @($Global:DumplingsStorage['__DumplingsWinGetSubmissionClaims'].Keys | Sort-Object)
        PublisherClaimed = $Global:DumplingsSessionStorage.ClaimNamespaces.ContainsKey('task.mozilla')
        Saved            = $savedSnapshot
        DiskFiles        = @(Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.yaml' | Select-Object -ExpandProperty Name)
        SubmitPolicies   = $submitPolicies
      }
    }
  }

  AfterAll {
    if ($savedPubProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $savedPubProvider }
    foreach ($pair in @(@('DumplingsPreference', $savedPreference, $oldPreference), @('DumplingsStorage', $savedStorage, $oldStorage))) {
      if ($pair[1]) { Set-Variable -Name $pair[0] -Scope Global -Value $pair[2] }
      else { Remove-Variable -Name $pair[0] -Scope Global -ErrorAction Ignore }
    }
  }

  It 'preserves ordered fanout and side effects for <Name>' -ForEach $Tasks {
    $after = Join-Path $root "Tasks/$Name/Script.ps1"
    $before = if ($Baseline) {
      (Resolve-Path -LiteralPath (Join-Path $Baseline "$Name/Script.ps1") -ErrorAction Stop).Path
    }

    $mozilla = $Name -like 'Mozilla.*'
    $locales = switch -Wildcard ($Name) {
      'Mozilla.Firefox.DeveloperEdition' { $firefoxLocales.Where({ $_ -ne 'multi' }); break }
      'Mozilla.Firefox*' { $firefoxLocales }
      'Mozilla.Thunderbird*' { $thunderbirdLocales }
    }
    $version = switch ($Name) {
      'Mozilla.Firefox' { '150.0' }
      'Mozilla.Firefox.DeveloperEdition' { '151.0b2' }
      'Mozilla.Firefox.ESR' { '140.9' }
      'Mozilla.Thunderbird' { '150.0' }
      'Mozilla.Thunderbird.ESR' { '148.1' }
      default { '2026-01-31' }
    }
    $targets = if ($mozilla) {
      foreach ($locale in $locales) {
        switch ($locale) { 'en-US' { $Name }; 'multi' { "$Name.MSIX" }; default { "$Name.$locale" } }
      }
    } else {
      foreach ($license in 'GPL', 'LGPL') {
        foreach ($shared in '', '.Shared') {
          foreach ($branch in ($Name -eq 'BtbN.FFmpeg' ? @('', '.8.1', '.9.1') : @('.7.1'))) {
            "$Name.$license$shared$branch"
          }
        }
      }
    }
    $seed = Get-Observation $after $Name new $null $locales
    $seed.Error | Should -BeNullOrEmpty
    $seed.State.Version | Should -BeExactly $version
    $seed.State.Installer.Count | Should -BeGreaterThan 0
    $cases = [ordered]@{
      new = 'New'; unchanged = ''; changed = 'Changed'; updated = 'Updated'; 'updated-changed' = 'Updated|Changed'
      rollback = 'Rollbacked'; force = 'Changed|Updated'; 'force-new' = 'New|Changed|Updated'
      disabled = 'Updated'; 'submit-failure' = 'Updated'
    }
    if ($mozilla) {
      $cases['publisher-denied'] = 'Updated'
      $cases['lock-failure'] = 'Updated'
      $cases['metadata-failure'] = 'Updated'
    }
    foreach ($scenario in $cases.Keys) {
      $b = if ($scenario -eq 'new') { $seed } else { Get-Observation $after $Name $scenario $seed.State $locales }
      $wantedError = if ($scenario -eq 'lock-failure') { 'Injected submit lock timeout' }
      $b.Error | Should -BeExactly $wantedError -Because $scenario
      if ($before) {
        $a = Get-Observation $before $Name $scenario $seed.State $locales -Legacy
        foreach ($field in $a.Keys) {
          if ($field -ceq 'SubmitPolicies') { continue }
          if (!(Test-ObjectValueEqual -Left $a[$field] -Right $b[$field])) { throw "${scenario}: mismatch in $field" }
        }
      }
      $b.Status | Should -BeExactly $cases[$scenario] -Because $scenario
      $fanout = $b.Status -match 'Updated' -and $scenario -notin 'publisher-denied', 'lock-failure'
      $notify = $b.Status -match 'Changed|Updated' -and $scenario -notin 'publisher-denied', 'lock-failure'
      $saved = $b.Status -match 'New|Changed|Updated' -and $scenario -notin 'disabled', 'publisher-denied'
      [bool]$b.Saved | Should -Be $saved -Because $scenario
      if ($saved) {
        $b.Saved.Version | Should -BeExactly $version -Because $scenario
        ($b.Saved.Installer.InstallerUrl -join '|') | Should -BeExactly ($seed.State.Installer.InstallerUrl -join '|') -Because $scenario
      }
      $b.FollowLog | Should -Be $notify -Because $scenario
      $b.Identifier | Should -BeExactly $Name -Because $scenario
      $wantedTargets = if ($fanout -and $scenario -ne 'disabled') { $targets }
      $submits = @($b.Trace.Where({ $_.Kind -eq 'Submit' }))
      ($submits.Identifier -join '|') | Should -BeExactly ($wantedTargets -join '|') -Because $scenario
      foreach ($submission in $submits) {
        $submission.Detail.Version | Should -BeExactly $version
        $installers = $submission.Detail.Installer
        if ($mozilla) {
          $index = [array]::IndexOf($targets, $submission.Identifier)
          $locale = $locales[$index]
          $arch = $Name -like 'Mozilla.Firefox*' ? 'x86|x64|arm64' : 'x86|x64'
          ($installers.Architecture -join '|') | Should -BeExactly $arch
          $extension = $locale -eq 'multi' ? 'msix' : 'exe'
          foreach ($entry in $installers) {
            $entry.InstallerUrl | Should -BeLike "*/$locale/*.$extension"
          }
          if ($locale -eq 'multi') {
            $b.SubmitPolicies[$submission.Identifier] | Should -BeNullOrEmpty
          } else {
            $b.SubmitPolicies[$submission.Identifier] | Should -BeExactly 'CachedOnly'
          }
        } else {
          $suffix = $submission.Identifier.Substring($Name.Length + 1)
          $license = $suffix.Split('.')[0].ToLowerInvariant()
          $shared = $suffix -match '\.Shared' ? '-shared' : ''
          $branch = $suffix -match '(\d+\.\d+)$' ? "n$($Matches[1])" : 'N-123-abc'
          $arch = $Name -eq 'BtbN.FFmpeg' ? 'x64|arm64' : 'x86'
          ($installers.Architecture -join '|') | Should -BeExactly $arch
          $platform = @{ x64 = 'win64'; arm64 = 'winarm64'; x86 = 'win32' }
          foreach ($entry in $installers) {
            $entry.InstallerUrl | Should -BeExactly "https://example.test/ffmpeg-$branch-$($platform[$entry.Architecture])-$license$shared.zip"
          }
        }
      }
      $queues = @($b.Trace.Where({ $_.Kind -eq 'Queue' }))
      if ($notify -and $scenario -ne 'disabled') {
        $keys = if ($fanout) { @("PackageState:${Name}:0", "PackageState:${Name}:0") } else { "PackageState:${Name}:0" }
        ($queues.Detail.Key -join '|') | Should -BeExactly ($keys -join '|') -Because $scenario
        foreach ($queue in $queues) {
          $queue.Detail.Session | Should -BeExactly $queue.Detail.Key
          $queue.FollowLog | Should -BeTrue
          $queue.Detail.Text | Should -Not -BeNullOrEmpty
        }
        if ($fanout) {
          $queues[0].Detail.Text | Should -Not -Match 'Offline manifest transport boundary'
          $queues[-1].Detail.Text | Should -Match 'Offline manifest transport boundary'
          $submits.Where({ $_.FollowLog }).Count | Should -Be 0
        }
      } else {
        $queues.Count | Should -Be ($scenario -eq 'lock-failure' ? 1 : 0) -Because $scenario
      }
      if ($mozilla -and $fanout) {
        $lockEvents = $b.Trace.Where({ $_.Kind -in 'Lock', 'Unlock', 'Submit', 'Sleep' })
        $wantedOrder = @('Lock') + @(foreach ($target in $targets) {
            if ($scenario -ne 'disabled') { 'Submit' }
            'Sleep'
          }) + 'Unlock'
        ($lockEvents.Kind -join '|') | Should -BeExactly ($wantedOrder -join '|') -Because $scenario
        $lockEvents[0].Detail.Name | Should -BeExactly 'DumplingsSubmitLockMozilla'
        $lockEvents[0].Detail.Timeout | Should -Be 10800000
        $sleeps = $lockEvents.Where({ $_.Kind -eq 'Sleep' })
        $sleeps.Count | Should -Be $targets.Count
        $sleeps.Where({ $_.Detail -ne 60 }).Count | Should -Be 0
      } else {
        $b.Trace.Where({ $_.Kind -eq 'Sleep' }).Count | Should -Be 0 -Because $scenario
      }
      if ($scenario -eq 'submit-failure') { ($b.Logs -join "`n") | Should -Match 'Injected submission failure' }
      if ($scenario -eq 'metadata-failure') { ($b.Logs -join "`n") | Should -Match 'Injected release metadata failure' }
      if ($EvidencePath) {
        $dir = New-Item -Path (Join-Path $EvidencePath $Name) -ItemType Directory -Force
        ConvertTo-Json -InputObject $b -Depth 50 | Set-Content -LiteralPath (Join-Path $dir.FullName "$scenario.after.json")
        if ($before) {
          ConvertTo-Json -InputObject $a -Depth 50 | Set-Content -LiteralPath (Join-Path $dir.FullName "$scenario.before.json")
        }
      }
    }
    $dryObs = Get-Observation $after $Name 'updated' $seed.State $locales -Dry $true
    $dryObs.DiskFiles.Count | Should -Be 0
    $dryObs.Saved | Should -BeNullOrEmpty
  }
}
