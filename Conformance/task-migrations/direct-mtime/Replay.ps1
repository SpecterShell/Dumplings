#Requires -Version 7.6
[CmdletBinding()]
param([switch]$PrepareOnly, [switch]$MetadataOnly, [string]$BaselinePath, [string]$EvidencePath)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
if (!$BaselinePath) { $BaselinePath = "$root/Sandbox/Evidence/direct-tracking" }
$BaselinePath = (Resolve-Path -LiteralPath $BaselinePath).Path
$evidence = $EvidencePath ? [IO.Path]::GetFullPath($EvidencePath) : (Join-Path $BaselinePath 'mtime')
$null = New-Item -ItemType Directory -Force "$evidence/candidates"
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
. "$PSScriptRoot/../ReplayContext.ps1"
. "$PSScriptRoot/../custom-single/Replay.ps1"
. "$PSScriptRoot/../tracked-batches/Sources.ps1"

function Invoke-Observation($id, $code, $prior, $stamp, $version, $payload, $force, $notesUri, $notesBody, [switch]$Legacy) {
  function Invoke-WebRequest($Uri, $Method = 'Get', $OutFile, [switch]$PassThru) {
    if ($notesUri -and $Uri -eq $notesUri) {
      $requests.Add("GET $Uri")
      if (!$notesBody) { throw 'Offline notes source unavailable' }
      return $notesBody
    }
    if ($Uri -eq 'http://www.360.cn/desktop/') { return @{ Links = @(@{ href = $url }) } }
    if ($Uri -in 'https://www.sysinfotools.com/mbox-exporter.php', 'https://pc.weixin.qq.com/') {
      return "<a id='downloadButton' href='$url'>Download</a>"
    }
    $requests.Add("$Method $Uri")
    if ($OutFile) { [IO.File]::Copy($payload, $OutFile, $true) }
    if (!$OutFile -or $PassThru) { @{ StatusCode = 200; Headers = @{ 'Last-Modified' = @($stamp) } } }
  }
  function Get-TempFile($Uri) {
    $path = Join-Path $work 'legacy-download.exe'
    Invoke-WebRequest -Uri $Uri -OutFile $path
    $path
  }
  function Read-ProductVersionFromExe {
    param([Parameter(ValueFromPipeline)]$Path)
    process {
      $readVersion = Get-ReplayVersion $Path
      if ($id -eq 'BartelsMedia.ShareMouse') { "v$readVersion" } else { $readVersion }
    }
  }
  function Read-FileVersionFromExe { param([Parameter(ValueFromPipeline)]$Path) process { Get-ReplayVersion $Path } }
  function Read-FileVersionRawFromExe { param([Parameter(ValueFromPipeline)]$Path) process { [version](Get-ReplayVersion $Path) } }
  function Read-ProductVersionRawFromExe { param([Parameter(ValueFromPipeline)]$Path) process { [version](Get-ReplayVersion $Path) } }
  function Read-ProductVersionFromMsi { param([Parameter(ValueFromPipeline)]$Path) process { Get-ReplayVersion $Path } }
  function Read-ProductVersionFromNSIS { param([Parameter(ValueFromPipeline)]$Path) process { Get-ReplayVersion $Path } }
  function Get-NsisInfo($Path) { @{ DisplayVersion = Get-ReplayVersion $Path } }
  function Get-ReplayVersion($Path) {
    if ((Get-FileHash -LiteralPath $Path).Hash -cne (Get-FileHash -LiteralPath $payload).Hash) {
      throw "Reader did not receive the downloaded fixture: $Path"
    }
    $version
  }

  $work = (New-Item -ItemType Directory "$scratch/$([guid]::NewGuid())").FullName
  [IO.File]::WriteAllText("$work/Script.ps1", $code)
  if ($prior) {
    if ($Legacy) {
      $prior | ConvertTo-Yaml -OutFile "$work/State.yaml"
    } else {
      [ordered]@{ StateFormat = 2; State = $prior } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
    }
  }
  Initialize-ReplayPreference $force $work
  $global:CustomSingleEvents = [Collections.Generic.List[object]]::new()
  $requests = [Collections.Generic.List[string]]::new()
  $global:DirectMtimeFixture = @{ Requests = $requests; Stamp = $stamp; Payload = $payload }
  $global:DumplingsStorage.CiscoDownloadPage = @(@{ href = $url })
  $config = Get-Content -LiteralPath "$root/Tasks/$id/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
  $task = $global:CustomSingleTask = New-ReplayPackageContext $id $work $config -Legacy:$Legacy
  try {
    Invoke-ReplayPackageScript $task -Legacy:$Legacy
    $effects = @($global:CustomSingleEvents.Where({ $_.Action -in 'Print', 'Write', 'Submit' }))
    foreach ($file in $task.InstallerFiles.Values) {
      if (!(Test-Path -LiteralPath $file)) { throw "Missing retained installer: $file" }
    }
    @{
      Candidate     = Copy-Object $task.CurrentState
      Outgoing      = $effects.Where({ $_.Action -eq 'Submit' }) | Select-Object -First 1 -ExpandProperty State
      Actions       = $effects.Action -join ','
      Queues        = @($global:CustomSingleEvents.Where({ $_.Action -eq 'Queue' })).Count
      Requests      = $requests.ToArray()
      IgnorePRCheck = [bool]$task.Config.IgnorePRCheck
      Logs          = $task.Logs.ToArray()
    }
  } finally {
    $retained = @($task.InstallerFiles.Values)
    Close-ReplayPackageContext $task
    Remove-Item -LiteralPath "$work/Script.ps1"
    foreach ($file in $retained) {
      if (Test-Path -LiteralPath $file) { throw "Installer was not cleaned up: $file" }
    }
  }
}

function Initialize-ReplayPreference($force, $work) {
  $global:DumplingsCache = $work
  $global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
  $global:DumplingsPreference = @{ Dry = $true; EnableWrite = $true; EnableSubmit = $true; EnableMessage = $true }
  if ($force) { $global:DumplingsPreference.Force = $true }
}

function Get-ComparableState($state) {
  if (!$state) { return }
  $copy = Copy-Object $state
  foreach ($key in 'LastModified', 'InstallerTracking', 'InstallerSignatures') { $copy.Remove($key) }
  $copy
}

$scratch = (New-Item -ItemType Directory "$evidence/replay-$([guid]::NewGuid())").FullName
Initialize-SingleReplay $scratch
& (Get-Module InstallerSignature -All | Select-Object -First 1) {
  function script:Get-InstallerSignatureObservation {
    @{ Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
  }
}
& (Get-Module InstallerTracking -All | Select-Object -First 1) {
  function script:Invoke-HttpInstallerHeaderProbe([uri]$Uri, $Method, $Header) {
    if ($Header.Count) { throw 'Unexpected probe headers' }
    $fixture = $global:DirectMtimeFixture
    $fixture.Requests.Add("$Method $($Uri.AbsoluteUri)")
    @{ StatusCode = 200; RequestUri = $Uri.AbsoluteUri; Headers = @{ 'Last-Modified' = $fixture.Stamp } }
  }
  function script:Invoke-HttpInstallerDownload([uri]$Uri, $DestinationPath, $Header) {
    if ($Header.Count) { throw 'Unexpected download headers' }
    $fixture = $global:DirectMtimeFixture
    $fixture.Requests.Add("GET $($Uri.AbsoluteUri)")
    [IO.File]::Copy($fixture.Payload, $DestinationPath, $true)
    @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = "Last-Modified: $($fixture.Stamp)" }
  }
}
$ids = '360.360DocProtect', '360.360VirtualVault', 'Apryse.Able2Extract.Professional', 'Belarc.Advisor',
'DigitalVolcanoSoftware.TaskCanvas', 'Evolis.BadgeStudio', 'MediaHuman.Collagerator',
'360.360DesktopLite', 'Cisco.WebexNetworkRecordingConverter', 'Cisco.WebexRecorderAndPlayer',
'CORPME.Legalia', 'Opticon.OPNCompanionApplication', 'SysInfoTools.MBOXExporterTool', 'Tencent.WeChat.Universal'
$metadataIds = 'BartelsMedia.MacroRecorder', 'BartelsMedia.ShareMouse',
'DigitalVolcanoSoftware.DuplicateCleaner.5', 'DigitalVolcanoSoftware.TextCrawler', 'DigitalVolcanoSoftware.TextCrawler.Pro',
'MediaHuman.LyricsFinder', 'MediaHuman.mTube', 'MediaHuman.VideoConverter'
$ids = if ($MetadataOnly) { $metadataIds } else { $ids + $metadataIds }
$baseline = Import-Csv "$BaselinePath/baseline.csv"
$oldStamp = 'Thu, 15 Jan 2026 12:00:00 GMT'
$newStamp = 'Fri, 16 Jan 2026 12:00:00 GMT'
$earlier = 'Wed, 14 Jan 2026 12:00:00 GMT'
foreach ($id in $ids) {
  $file = "$id/Script.ps1"
  $source = "$root/Tasks/$file"
  $before = "$BaselinePath/originals/$file"
  $expectedHash = $baseline.Where({ $_.File -ceq $file }, 'First')[0].Before
  if ((Get-FileHash -LiteralPath $before).Hash -cne $expectedHash) { throw "Baseline changed: $file" }
  $legacy = [IO.File]::ReadAllText($before)
  $installer = [regex]::Match($legacy, '(?ms)\Afunction Read-Installer \{.*?^\}\s+(?<discovery>.*?^\})\r?\n\s*(?:# Last Modified\r?\n)?(?:\$Object\d+ = Invoke-WebRequest [^\r\n]+ -Method Head|\$this\.CurrentState\.LastModified =)').Groups['discovery'].Value
  $notesUri = $null
  $metadataFunction = ''
  $enrich = ''
  if ($id -in $metadataIds) {
    $notes = [regex]::Match($installer, '(?ms)\Afunction Get-ReleaseNotes \{(?<body>.*?^\})\s+')
    if (!$notes.Success -or [regex]::Matches($installer, '\$this\.CurrentState\.Installer \+=').Count -ne 1) {
      throw "Unsupported metadata source: $file"
    }
    $body = $notes.Groups['body'].Value.ReplaceLineEndings("`n").Replace('$this.CurrentState.', '$State.')
    $body = $body -creplace '(?m)^([ \t]*)\$_ \| Out-Host\n[ \t]*\$this\.Log\(\$_, ''Warning''\)$', '$1Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_'
    $body = $body -creplace '(?m)^([ \t]*)\$this\.Log\(("[^\n]+"), ''Warning''\)$', '$1Write-DumplingsTaskLog -Context $Context -Level Warning -Message $2'
    $notesUri = [regex]::Match($body, "Invoke-WebRequest -Uri '([^']+)'").Groups[1].Value
    if (!$notesUri) { throw "Missing release-note fixture endpoint: $file" }
    $metadataFunction = "function Get-ReleaseNotes {`n  param([Collections.IDictionary]`$State)`n`n$($body.TrimStart("`r", "`n"))`n`n"
    $installer = $installer.Substring($notes.Length)
    $enrich = 'if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }' + "`n"
  }
  $reader = [regex]::Match($legacy, '(?m)^  \$this\.CurrentState\.Version = (?<reader>[^\r\n]+)').Groups['reader'].Value.Replace('$InstallerFile', '$Path')
  if (!$installer -or !$reader -or $legacy -notmatch '\.LastState\.LastModified\) \{\s+\$this\.Log[^\r\n]+\r?\n\s+return') { throw "Unsupported source: $file" }
  $url = switch ($id) {
    '360.360DesktopLite' { 'https://cdn.test/360DesktopLite.exe' }
    'Cisco.WebexNetworkRecordingConverter' { 'https://cdn.test/NBRConverter.msi' }
    'Cisco.WebexRecorderAndPlayer' { 'https://cdn.test/atrecply.msi' }
    'SysInfoTools.MBOXExporterTool' { 'https://cdn.test/mbox-exporter.exe' }
    'Tencent.WeChat.Universal' { 'https://cdn.test/wechat.exe' }
    default { [regex]::Match($installer, "'(https?://[^']+)'").Groups[1].Value }
  }
  $template = @'


$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) __READER__ }
}
__ENRICH__Complete-DumplingsTaskUpdate -Context $Context -Update $Result
'@
  $liveHash = (Get-FileHash -LiteralPath $source).Hash
  $candidate = if ($liveHash -ceq $expectedHash) {
    ('param($Context)' + "`n`n" + ($metadataFunction + $installer).Replace('$this.CurrentState', '$Context.CurrentState') +
    $template.Replace('__READER__', $reader).Replace('__ENRICH__', $enrich) + "`n").ReplaceLineEndings("`r`n")
  } else {
    # Replay the adopted script as written, including its logging and enrichment.
    $live = [IO.File]::ReadAllText($source)
    if ($live -notmatch '^param\(\$Context\)' -or $live -notmatch "(?m)^  Validator\s+= 'LastModified'\r?$") { throw "Expected a functional Last-Modified candidate: $file" }
    $live
  }
  $candidatePath = "$evidence/candidates/$file"
  $null = New-Item -ItemType Directory -Force (Split-Path $candidatePath)
  [IO.File]::WriteAllText($candidatePath, $candidate)
  if ($PrepareOnly) { continue }

  $prior = @{ Installer = @(@{}) }
  New-ReplayPayload "$scratch/original"
  New-ReplayPayload "$scratch/rebuild" -Rebuilt
  $prior = [ordered]@{
    Version = '2.0'; LastModified = $oldStamp
    Installer = @([ordered]@{ InstallerUrl = $url; InstallerSha256 = (Get-FileHash "$scratch/original").Hash })
    Locale    = @()
  }
  if ($id -eq 'CORPME.Legalia') {
    $prior.Installer[0].Architecture = 'x86'
    $prior.Installer[0].InstallerType = 'msi'
  }
  if ($notesUri) {
    $prior.ReleaseTime = '2026-01-10'
    $prior.Locale = @([ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Previously accepted notes' })
  }
  $matrix = @(
    @{ Name = 'New'; Stamp = $oldStamp; Version = '2.0'; Payload = 'original'; New = $true; Actions = 'Print,Write' }
    @{ Name = 'FirstVerification'; Stamp = $oldStamp; Version = '2.0'; Payload = 'original'; Actions = 'Write' }
    @{ Name = 'FastMatch'; Stamp = $oldStamp; Version = '2.0'; Payload = 'original'; Actions = '' }
    @{ Name = 'EvidenceChanged'; Stamp = $newStamp; Version = '2.0'; Payload = 'original'; Actions = 'Write' }
    @{ Name = 'Rebuilt'; Stamp = $newStamp; Version = '2.0'; Payload = 'rebuild'; Actions = 'Print,Write,Submit' }
    @{ Name = 'Rollback'; Stamp = $newStamp; Version = '1.0'; Payload = 'rebuild'; Actions = 'Print,Write,Submit' }
    @{ Name = 'Updated'; Stamp = $newStamp; Version = '3.0'; Payload = 'rebuild'; Actions = 'Print,Write,Submit' }
    @{ Name = 'RegressedDate'; Stamp = $earlier; Version = '3.0'; Payload = 'rebuild'; Actions = '' }
    @{ Name = 'RegressedTrackedDate'; Stamp = $earlier; Version = '3.0'; Payload = 'rebuild'; Actions = '' }
    @{ Name = 'ForcedRegressedDate'; Stamp = $earlier; Version = '3.0'; Payload = 'rebuild'; Force = $true; Actions = 'Print,Write,Submit' }
    @{ Name = 'Forced'; Stamp = $oldStamp; Version = '2.0'; Payload = 'original'; Force = $true; Actions = 'Print,Write,Submit' }
  )
  if ($notesUri) {
    $matrix += @{ Name = 'NotesUnavailable'; Stamp = $newStamp; Version = '3.0'; Payload = 'rebuild'; Actions = 'Print,Write,Submit' }
  }
  $observations = [ordered]@{}
  foreach ($case in $matrix) {
    $last = if (!$case.New) { $prior }
    $fixtureNotes = 'Offline fixture: fixed startup.'
    $notesBody = if ($notesUri -and $case.Name -ne 'NotesUnavailable') {
      switch -Wildcard ($id) {
        'BartelsMedia.*' { "<table><tr><td>01/16/2026</td><td>$($case.Version)</td><td>$fixtureNotes</td></tr></table>" }
        'DigitalVolcanoSoftware.DuplicateCleaner.*' { "<h4>v$($case.Version) 16th January 2026</h4><p>$fixtureNotes</p><h4>Previous</h4>" }
        'DigitalVolcanoSoftware.TextCrawler*' { "<div><strong>$($case.Version)</strong> 16 January 2026<p>$fixtureNotes</p></div>" }
        'MediaHuman.*' { "<h4>Version $($case.Version)</h4><p>January 16, 2026</p><p>$fixtureNotes</p><h4>Previous</h4>" }
      }
    }
    $arguments = @($last, $case.Stamp, $case.Version, "$scratch/$($case.Payload)", [bool]$case.Force, $notesUri, $notesBody)
    $old = Invoke-Observation $id $legacy @arguments -Legacy
    if ($case.Name -in 'FastMatch', 'RegressedTrackedDate') { $arguments[0] = $verified }
    $new = Invoke-Observation $id $candidate @arguments
    if ($case.Name -eq 'FirstVerification') { $verified = $new.Candidate }
    if ($new.Actions -cne $case.Actions -or $new.IgnorePRCheck) { throw "$id/$($case.Name): unexpected effects ($($new.Actions)) or PR bypass" }
    $expectedRequests = @()
    if (!$case.Force -and !$case.New) { $expectedRequests += "HEAD $url" }
    if ($case.Name -notin 'FastMatch', 'RegressedDate', 'RegressedTrackedDate') { $expectedRequests += "GET $url" }
    if ($notesUri -and $case.Actions -like 'Print,*') { $expectedRequests += "GET $notesUri" }
    if (($new.Requests -join '|') -ine ($expectedRequests -join '|')) { throw "$id/$($case.Name): unexpected requests $($new.Requests)" }
    if ($notesUri -and $case.Actions -like 'Print,*') {
      $state = $new.Outgoing ?? $new.Candidate
      if ($case.Name -eq 'NotesUnavailable') {
        if ($state.ReleaseTime -or $state.Locale.Count -or ($new.Logs -join ' ') -notmatch 'Offline notes source unavailable') {
          throw "$id : metadata failure must warn without blocking the update or leaking prior metadata"
        }
      } elseif ($state.ReleaseTime -ne '2026-01-16' -or ($state.Locale.Value -join ' ') -notmatch [regex]::Escape($fixtureNotes)) {
        throw "$id/$($case.Name): expected nonempty fixture notes and release date"
      }
    }
    if ($case.Name -in 'FirstVerification', 'FastMatch' -and
      (!(Test-ObjectValueEqual (Get-ComparableState $prior) (Get-ComparableState $new.Candidate)) -or $old.Actions)) {
      throw "$id/$($case.Name): unchanged package values or legacy no-op differ"
    }
    if ($case.Name -in 'RegressedDate', 'RegressedTrackedDate' -and
      ($old.Actions -or $new.Outgoing -or $new.Queues -or $new.Logs -notcontains 'Installer tracking: OlderLastModified')) {
      throw "$id/$($case.Name): regressed timestamp must not publish"
    }
    if ($case.Name -in 'New', 'EvidenceChanged', 'Rebuilt', 'Rollback', 'Updated', 'Forced', 'ForcedRegressedDate', 'NotesUnavailable') {
      $headerOnlySubmission = $id -eq 'CORPME.Legalia' -and $case.Name -eq 'EvidenceChanged'
      if ($headerOnlySubmission -and (!$old.IgnorePRCheck -or $old.Actions -cne 'Print,Write,Submit' -or $new.Outgoing)) {
        throw "$id/$($case.Name): expected to suppress the old header-only submission"
      }
      $fields = if ($headerOnlySubmission) { 'Candidate' } else { 'Candidate', 'Outgoing' }
      foreach ($field in $fields) {
        $expected = Get-ComparableState $old[$field]
        if ($notesUri -and $case.Name -eq 'EvidenceChanged' -and $field -eq 'Candidate') {
          $expected.ReleaseTime = $prior.ReleaseTime
          $expected.Locale = $prior.Locale
        }
        if (!(Test-ObjectValueEqual $expected (Get-ComparableState $new[$field]))) {
          throw "$id/$($case.Name): $field differs: $($old[$field] | ConvertTo-Json -Depth 12 -Compress) vs $($new[$field] | ConvertTo-Json -Depth 12 -Compress)"
        }
      }
      if (!$headerOnlySubmission -and $old.Actions -cne $new.Actions) { throw "$id/$($case.Name): effects differ" }
    }
    $observations[$case.Name] = @{ Legacy = $old; Tracked = $new }
  }
  @{ CandidateSha256 = (Get-FileHash -LiteralPath $candidatePath).Hash; Cases = $observations } |
    ConvertTo-Json -Depth 40 | Set-Content -LiteralPath "$evidence/$id.json"
  Write-Output "$id : $($matrix.Count) comparisons passed"
}
