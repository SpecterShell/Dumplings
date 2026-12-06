#Requires -Version 7.4
[CmdletBinding()]
param(
  [string]$BaselinePath,
  [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
if (!$BaselinePath) { $BaselinePath = "$root/Sandbox/Evidence/direct-tracking" }
$BaselinePath = (Resolve-Path -LiteralPath $BaselinePath).Path
$out = "$BaselinePath/etag"
$report = "$out/report.csv"
$planPath = "$out/bulk-plan.csv"
$rows = @(Import-Csv -LiteralPath $report)

if ($Apply) {
  $plan = @(Import-Csv -LiteralPath $planPath)
  $passed = Import-Csv -LiteralPath "$out/bulk-passed.csv" -ErrorAction Stop
  $planHash = (Get-FileHash -LiteralPath $planPath).Hash
  $byFile = @{}
  foreach ($row in $rows) { $byFile[$row.File] = $row }
  foreach ($entry in $plan) {
    $file = $entry.File
    if ($file -notmatch '^[^/\\:]+/Script(?:\.[a-z0-9]+)?\.ps1$' -or $file -match '^(Cjwdev|Invantive)\.' -or $byFile[$file].Disposition -ne 'Deferred') {
      throw "Bulk batch does not own $file"
    }
    if ($entry.Disposition -ne 'Migrated') { continue }
    if ($entry.Group -notin $passed.Group -or $passed[0].PlanHash -cne $planHash) {
      throw "No passing lifecycle replay for $($entry.Group) in this plan"
    }
    if ((Get-FileHash -LiteralPath "$root/Tasks/$file").Hash -cne $entry.Before -or
      (Get-FileHash -LiteralPath "$out/staged/$file").Hash -cne $entry.After) { throw "Script changed since staging: $file" }
  }
  foreach ($entry in $plan) {
    if ($entry.Disposition -eq 'Migrated') {
      Copy-Item -LiteralPath "$out/staged/$($entry.File)" -Destination "$root/Tasks/$($entry.File)"
    }
    $byFile[$entry.File].Disposition = $entry.Disposition
    $byFile[$entry.File].Reason = $entry.Reason
  }
  $rows | Export-Csv -LiteralPath $report -NoTypeInformation -Encoding utf8
  return
}

Import-Module powershell-yaml

function Get-PlainTokens([string]$Source) {
  $tokens = $errors = $null
  $null = [Management.Automation.Language.Parser]::ParseInput($Source, [ref]$tokens, [ref]$errors)
  ($tokens.Where({ $_.Kind -notin 'NewLine', 'Comment', 'EndOfInput' }).Text -join ' ').ToLowerInvariant()
}

# The approved branches all submit different bytes regardless of version ordering.
$standardTail = @'
if ($Global:DumplingsPreference.Contains('Force')) {
  $this.CurrentState.ETag = @($ETag)
  Read-Installer
  $this.Print()
  $this.Write()
  $this.Message()
  $this.Submit()
  return
}
if ($this.Status.Contains('New')) {
  $this.CurrentState.ETag = @($ETag)
  Read-Installer
  $this.Print()
  $this.Write()
  return
}
if ($ETag -in $this.LastState.ETag) {
  return
}
Read-Installer
if ([string]::IsNullOrWhiteSpace($this.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}
if ($this.CurrentState.Installer[0].InstallerSha256 -eq $this.LastState.Installer[0].InstallerSha256) {
  $this.CurrentState.ETag = $this.LastState.ETag + $ETag
  $this.Write()
  return
}
$this.CurrentState.ETag = @($ETag)
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  $this.Config.IgnorePRCheck = $true
}
$this.Print()
Write-DumplingsTaskState -Context $this
Send-DumplingsTaskMessage -Context $this -FollowLog
Submit-DumplingsTaskManifest -Context $this
'@
$approvedTail = Get-PlainTokens $standardTail
$approvedStrictForce = Get-PlainTokens ($standardTail.Replace(".Contains('Force')", ".Contains('Force') -and " + '$Global:DumplingsPreference.Force'))
$approvedSwitch = Get-PlainTokens ($standardTail.Substring(0, $standardTail.IndexOf('if (($CustomSingleUpdate')) + @'
switch -Regex ($CustomSingleUpdate.StatusFlags -join '|') {
  'Updated|Rollbacked' {
    $this.Print()
    Write-DumplingsTaskState -Context $this
    Send-DumplingsTaskMessage -Context $this -FollowLog
    Submit-DumplingsTaskManifest -Context $this
  }
  default {
    $this.Config.IgnorePRCheck = $true
    $this.Print()
    Write-DumplingsTaskState -Context $this
    Send-DumplingsTaskMessage -Context $this -FollowLog
    Submit-DumplingsTaskManifest -Context $this
  }
}
'@)
$entryUrl = '\$this\.CurrentState\.Installer\[0\]\.InstallerUrl'
$simple = '\$InstallerFile\s*\|\s*(Read-(?:ProductVersionFrom(?:Exe|Msi|MSIX|NSIS)|FileVersionFromExe))'
$raw = '\(\$InstallerFile\s*\|\s*Read-ProductVersionRawFromExe\)\.ToString\((?:3)?\)'
$msiInfo = '\(Get-MsiInstallerInfo -Path \$InstallerFile\)\.DisplayVersion'

function Stage-Task($row, $baseline) {
  $file = $row.File
  $original = "$BaselinePath/originals/$file"
  $source = [IO.File]::ReadAllText($original)
  $before = (Get-FileHash -LiteralPath $original).Hash
  $result = [pscustomobject][ordered]@{ File = $file; Disposition = 'Held'; Reason = ''; Group = ''; Before = $before; After = ''; Mapping = ''; Prefix = ''; Reader = ''; Enrichment = '' }
  if ($before -cne $baseline.Before -or $before -cne (Get-FileHash -LiteralPath "$root/Tasks/$file").Hash) {
    $result.Reason = 'Snapshot or worktree hash differs from the recorded original; ownership not established.'
    return $result
  }
  $tok = $err = $null
  $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$tok, [ref]$err)
  $top = @($ast.EndBlock.Statements)
  $functions = @($top.Where({ $_ -is [Management.Automation.Language.FunctionDefinitionAst] }))
  $reader = $functions.Where({ $_.Name -eq 'Read-Installer' })
  $metadata = $functions.Where({ $_.Name -in 'Get-ReleaseNotes', 'Get-ReleaseTime' })
  $force = $top.Where({ $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text -match '^if \(\$Global:DumplingsPreference\.Contains\(' })
  if ($err -or $reader.Count -ne 1 -or $metadata.Count -gt 1 -or $functions.Count -ne 1 + $metadata.Count -or $force.Count -ne 1 -or $top[0] -ne $reader[0]) {
    $result.Reason = 'Custom lifecycle/function layout; cannot isolate a single reader and optional enrichment.'
    return $result
  }
  $forceIndex = [array]::IndexOf($top, $force[0])
  $tail = $source.Substring($force[0].Extent.StartOffset)
  $control = Get-PlainTokens ($tail.ReplaceLineEndings("`n") -replace '(?im)^ *\$this\.Log\([^\r\n]*\) *$', '' -replace '(?im)^ *Get-Release(?:Notes|Time) *$', '')
  if ($source -match '(?i)\$this\.LastState\.(?:LastModified|ContentLength)\b') { $result.Reason = 'Additional legacy validator besides ETag.' }
  elseif ($reader[0].Extent.Text -match '(?i)CurrentState\.Installer\s*\+=') { $result.Reason = 'Reader builds the outgoing installer list from the parsed version; discovery and tracking are not separable.' }
  elseif ($control -cnotin $approvedTail, $approvedStrictForce, $approvedSwitch) {
    $result.Reason = if ($tail -match 'FallbackUpdate' -or ($tail -match 'switch -Regex \(\$this.Check\(\)\)' -and $tail.IndexOf('switch -Regex') -lt $tail.IndexOf('$ETag -in'))) {
      'Independent version check can submit before the ETag gate; tracker-only decisions do not preserve that fallback.'
    } else { 'Legacy class-based submit switch, including its distinct rollback pattern and PR bypass, is outside the approved effect sequence.' }
  }
  if ($result.Reason) { return $result }
  $tag = $top[$forceIndex - 1].Extent.Text
  $probe = $top[$forceIndex - 2]
  $probeVar = ''
  if ($tag -match '^\$ETag\s*=\s*\((Invoke-WebRequest .+)\)\.Headers\.ETag\[0\]$') {
    $request = $Matches[1]
    $probeStart = $top[$forceIndex - 1].Extent.StartOffset
  } elseif ($tag -match '^\$ETag\s*=\s*(\$\w+)\.Headers\.ETag\[0\]$') {
    $probeVar = $Matches[1]
    $request = $probe.Extent.Text -replace ('^' + [regex]::Escape($probeVar) + '\s*=\s*'), ''
    $probeStart = $probe.Extent.StartOffset
  } else { $request = '' }
  $probeKind = 'HEAD'
  if ($request -match ('^Get-WebResponseHeader -Uri ' + $entryUrl + ' -Method GET -UserAgent \$DumplingsBrowserUserAgent$')) {
    $probeKind = 'GET browser UA'
  } elseif ($request -notmatch "^Invoke-WebRequest -Uri $entryUrl -Method Head$") {
    $result.Reason = switch -Regex ($probe.Extent.Text) {
      'Get-WinGetDeliveryOptimizationResponseHeader' { 'Delivery Optimization probe supplies ETag; the standard WinINet probe has a different transport and response contract.'; break }
      '\.Headers\[' { 'Legacy WebRequest GET returns a scalar ETag and explicitly closes the response; this request/disposal pattern is not replayed.'; break }
      default { 'Probe uses a different target, verb or header expression from the approved HEAD and browser-UA GET requests.' }
    }
    return $result
  }
  $prefix = $source.Substring($reader[0].Extent.EndOffset, $probeStart - $reader[0].Extent.EndOffset)
  if ($prefix -match '\$this\.CurrentState\.(?:Version|RealVersion)\s*=') {
    $result.Reason = 'Version or RealVersion comes from discovery rather than the downloaded bytes.'
    return $result
  }
  $installerAssignment = { param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$this.CurrentState.Installer' }
  if ($top.Where({ & $installerAssignment $_ }).Count -ne 1 -or $ast.FindAll($installerAssignment, $true).Count -ne 1) {
    $result.Reason = 'Multiple or conditional installer entries; a single index-0 legacy hash does not cover the candidate.'
    return $result
  }
  if ($prefix -match '\$DirectETagUpdate\b') { $result.Reason = 'Discovery already uses the decision variable name.'; return $result }
  if ($metadata) {
    $meta = $metadata[0].Extent.Text
    $metaBody = $meta.Substring($meta.IndexOf('{') + 1)
    if ($metaBody -match '\$(?:CandidateState|ETag|InstallerFile)\b' -or
      ($probeVar -and $metaBody -match ([regex]::Escape($probeVar) + '\b') -and
      $metaBody -notmatch ('(?m)^\s*' + [regex]::Escape($probeVar) + '\s*='))) {
      $result.Reason = 'Enrichment references the old ETag/probe response or reads a script-scoped installer path; candidate-only enrichment cannot reuse it verbatim.'
      return $result
    }
    if ($metadata[0].Body.ParamBlock -or $metaBody -match '\$this\.CurrentState\.(?:Installer|Version|RealVersion)\s*(?:\+=|=(?!=))') {
      $result.Reason = 'Enrichment changes checked installer/version data or uses a custom parameter contract.'
      return $result
    }
    $candidateParam = '  param([Collections.IDictionary]$CandidateState)'
    $rewrittenBody = $metaBody.Replace('$this.CurrentState', '$CandidateState')
    $prefix = $prefix.Replace($meta, $meta.Substring(0, $meta.IndexOf('{') + 1) + "`r`n" + $candidateParam + $rewrittenBody)
    $result.Enrichment = $metadata[0].Name
  }
  $statements = @($reader[0].Body.EndBlock.Statements)
  $text = @($statements.Extent.Text)
  if ($text.Count -and $text[0] -match "^\`$InstallerUrl = $entryUrl$") { $text = @($text | Select-Object -Skip 1); $url = '\$InstallerUrl' } else { $url = $entryUrl }
  $downloadPattern = '^\$this\.InstallerFiles\[' + $url + '\] = \$InstallerFile = Get-TempFile -Uri ' + $url + '$'
  $hashPattern = '^\$this\.CurrentState\.Installer\[0\]\[[''"]InstallerSha256[''"]\] = \(Get-FileHash -Path \$InstallerFile -Algorithm [''"]?SHA256[''"]?\)\.Hash$'
  $version = $null
  if ($statements.Count -eq 1 -and $statements[0] -is [Management.Automation.Language.ForEachStatementAst] -and
    $statements[0].Variable.Extent.Text -ceq '$Installer' -and $statements[0].Condition.Extent.Text -ceq '$this.CurrentState.Installer') {
    $body = @($statements[0].Body.Statements.Extent.Text)
    if ($body.Count -eq 4 -and $body[0] -ceq '$this.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl' -and
      $body[2] -ceq '$this.CurrentState.Version = $InstallerInfo.DisplayVersion' -and
      $body[3] -ceq '$Installer[''InstallerSha256''] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash' -and
      $body[1] -match '^\$InstallerInfo = (Get-InstallShieldMsiInfo -Path \$InstallerFile -Name ''[^'']+'')$') {
      $version = '(' + $Matches[1] + ').DisplayVersion'
    } elseif ($body.Count -eq 3) {
      $result.Reason = 'InstallShield wrapper reader never records a SHA256; historical equality cannot distinguish old bytes from a rebuild.'
      return $result
    }
  }
  if (!$metadata -and $text.Count -eq 3 -and $text[0] -match '\$Script:InstallerFile' -and $prefix -notmatch '\$InstallerFile\b') {
    $text[0] = $text[0].Replace('$Script:InstallerFile', '$InstallerFile')
  }
  if (!$version -and ($text.Count -notin 3, 4 -or $text[0] -notmatch $downloadPattern -or $text[-1] -notmatch $hashPattern -or $text[1] -notmatch "^\`$this\.CurrentState\.Version = ($simple|$raw|$msiInfo)$")) {
    $result.Reason = switch -Regex ($reader[0].Extent.Text) {
      'Rename-Item' { 'Reader renames the retained installer; tracking requires an immutable input path.'; break }
      'ProductCode|AppsAndFeaturesEntries|NestedInstallerFiles' { 'Version reader also populates installer metadata or nested paths; the current reader contract only returns versions.'; break }
      'Expand-|7z.exe|Read-MsiProperty' { 'Reader extracts or inspects a nested payload; extraction, metadata and ownership need their own replay.'; break }
      'Script:InstallerFile' { 'Reader stores a script-scoped installer path for downstream logic.'; break }
      default { 'Reader statement sequence differs: ' + (($reader[0].Body.EndBlock.Statements | ForEach-Object { ($_.Extent.Text -split '\r?\n')[0].Trim() }) -join '; ') }
    }
    return $result
  }
  if (!$version) { $version = $Matches[1] }
  $readerLines = @('  ReadVersion = { param($InstallerFile) ' + $version + ' }')
  $group = $version
  if ($text.Count -eq 4) {
    if ($text[2] -notmatch '^\$this\.CurrentState\.RealVersion = (\$InstallerFile \| Read-ProductVersionFromExe|\$this\.CurrentState\.Version\.Split\(''\.''\)\[0\.\.2\] -join ''\.'')$') {
      $result.Reason = 'RealVersion uses an unrecognized parser or normalization rule.'
      return $result
    }
    $real = $Matches[1].Replace('$this.CurrentState.Version', '$Version')
    $readerLines = @('  ReadVersion = {', '    param($InstallerFile)', ('    $Version = ' + $version), ('    @{ Version = $Version; RealVersion = ' + $real + ' }'), '  }')
    $group += "; $real"
  }
  $configPath = Join-Path (Split-Path "$root/Tasks/$file") 'Config.yaml'
  $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Yaml -Ordered
  if ($config.CheckVersionOnly -or $config.IgnorePRCheck) {
    $result.Reason = 'Config overrides version comparison or forces PR-check bypass; do not fold into the standard guard policy.'
    return $result
  }
  $stateDir = Split-Path $configPath
  $saved = Get-Item -LiteralPath "$stateDir/State.yaml" -ErrorAction SilentlyContinue
  $legacy = "  LegacyState = @{ ValidatorField = 'ETag' }"
  if (!$saved -and !(Get-ChildItem -LiteralPath $stateDir -Filter 'Log_*.yaml' -File)) {
    $result.Mapping = 'No accepted state'
  } elseif (!$saved) {
    $result.Reason = 'Historical logs exist but State.yaml is missing; accepted artifact mapping is ambiguous.'
    return $result
  } else {
    $state = Get-Content -LiteralPath $saved.FullName -Raw | ConvertFrom-Yaml -Ordered
    if (!$state.Version -or $state.InstallerTracking -or @($state.Installer).Count -ne 1 -or
      !$state.Installer[0].InstallerUrl -or $state.Installer[0].InstallerSha256 -notmatch '^[0-9a-f]{64}$' -or !$state.Contains('ETag')) {
      $result.Reason = 'Accepted state lacks an unambiguous single URL, SHA256 and ETag mapping, or is already tracked.'
      return $result
    }
    $result.Mapping = 'Accepted ETag and index-0 SHA256 verified'
  }
  $lines = @(
    '$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $this -InstallerTracking @{'
    "  Validator = 'ETag'"
    $legacy
    if ($probeKind -eq 'GET browser UA') {
      "  Method = 'GET'"
      '  RequestKey = "browser-ua-get-v1:$DumplingsBrowserUserAgent"'
      '  Probe = { param($Uri, $Options) Get-WebResponseHeader -Uri $Uri -Method $Options.Method -UserAgent $DumplingsBrowserUserAgent }'
    }
    $readerLines
    '  AllowRollback = $true'
    '}'
    if ($metadata) { 'if ($DirectETagUpdate.NeedsMetadata) { ' + $metadata[0].Name + ' -CandidateState $DirectETagUpdate.CandidateState }' }
    'Complete-DumplingsTaskUpdate -Context $this -Update $DirectETagUpdate'
  )
  $next = ($prefix.Trim() + "`r`n`r`n" + ($lines -join "`r`n") + "`r`n").ReplaceLineEndings("`r`n")
  $parsed = [Management.Automation.Language.Parser]::ParseInput($next, [ref]$tok, [ref]$err)
  if ($err) { throw "Generated invalid script: $file : $err" }
  $originalDiscovery = @($top[0..($forceIndex - 1)].Where({ $_.Extent.StartOffset -lt $probeStart -and $_ -notin $functions }).Extent.Text)
  $newDiscovery = @($parsed.EndBlock.Statements.Where({ $_ -isnot [Management.Automation.Language.FunctionDefinitionAst] }))[0..($originalDiscovery.Count - 1)].Extent.Text
  if (($originalDiscovery -join "`n").ReplaceLineEndings() -cne ($newDiscovery -join "`n").ReplaceLineEndings()) { throw "Discovery changed: $file" }
  $expectedExpressions = if ($real) { @($version, ('@{ Version = $Version; RealVersion = ' + $real + ' }')) } else { @($version) }
  $readerBlock = $parsed.FindAll({
      param($node)
      $node -is [Management.Automation.Language.HashtableAst] -and $node.KeyValuePairs.Item1.Value -contains 'ReadVersion'
    }, $true)[0].KeyValuePairs.Where({ $_.Item1.Value -eq 'ReadVersion' })[0].Item2
  $body = $readerBlock.PipelineElements[0].Expression.ScriptBlock.EndBlock.Statements
  $emitted = if ($real) { @($body[0].Right.Extent.Text, $body[1].Extent.Text) } else { @($body[0].Extent.Text) }
  if (($emitted -join "`n") -cne ($expectedExpressions -join "`n")) { throw "Reader expression changed: $file" }
  if ($metadata) {
    $emittedMeta = $parsed.EndBlock.Statements.Where({ $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $metadata[0].Name })[0].Extent.Text
    $emittedBody = $emittedMeta.Substring($emittedMeta.IndexOf('{') + 1)
    $restoredBody = $emittedBody.Replace("`r`n" + $candidateParam, '').Replace('$CandidateState', '$this.CurrentState')
    if ($restoredBody.ReplaceLineEndings() -cne $metaBody.ReplaceLineEndings()) { throw "Enrichment changed: $file" }
  }
  $path = "$out/staged/$file"
  $null = New-Item -ItemType Directory -Path (Split-Path $path) -Force
  [IO.File]::WriteAllText($path, $next)
  $result.After = (Get-FileHash -LiteralPath $path).Hash
  $result.Prefix = 'Discovery AST extents unchanged'
  $result.Reader = $group
  $lifecycle = if ($control -ceq $approvedStrictForce) { 'strict force' } elseif ($control -ceq $approvedSwitch) { 'submit switch' } else { 'standard' }
  $result.Group = ($group + ' / ' + ($result.Enrichment ? $result.Enrichment : 'none') + " / $probeKind / $lifecycle")
  $result.Reason = "AST and offline lifecycle group: $($result.Group). $($result.Mapping). Rollback allowed; duplicate PR checks retained."
  $result.Disposition = 'Migrated'
  $result
}

$baselineByFile = @{}
foreach ($entry in (Import-Csv -LiteralPath "$BaselinePath/baseline.csv")) { $baselineByFile[$entry.File] = $entry }
$planned = foreach ($row in $rows.Where({ $_.Disposition -eq 'Deferred' -and $_.File -notmatch '^(Cjwdev|Invantive)\.' })) {
  Stage-Task $row $baselineByFile[$row.File]
}
$planned | Export-Csv -LiteralPath $planPath -NoTypeInformation -Encoding utf8
$planned | Group-Object Disposition, Group | Select-Object Count, Name
