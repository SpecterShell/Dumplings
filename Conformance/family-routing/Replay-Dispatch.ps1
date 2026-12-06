# Instantiate synthetic engines from the fixture. The production dispatcher chooses which
# callbacks run; this adapter only records observations requested by the conformance suite.
param([Collections.IDictionary]$Definitions, [Collections.IDictionary]$Request, [string]$Directory)

$trace = @{ Probes = @(); Inspections = @(); LayoutDecodes = 0 }
$plugins = foreach ($id in $Definitions.Keys) {
  $definition = $Definitions[$id]
  $probe = {
    param($Path, $Options)
    $artifact = [IO.Path]::GetFileName($Path)
    $Options.Trace.Probes += $id
    $record = $definition.probes[$artifact]
    if (!$record) { return @{ Applicability = 'mismatch' } }
    if ($record.layoutToken) { $Options.Trace.LayoutDecodes++ }
    return @{ Applicability = $record.applicability; Role = $record.role; Context = $record.layoutToken }
  }.GetNewClosure()
  $operations = @{}
  if ('inspect' -in $definition.capabilities) {
    $operations.Inspect = {
      param($Path, $Options, $Probe)
      $Options.Trace.Inspections += $id
      $artifact = [IO.Path]::GetFileName($Path)
      $inspection = $definition.inspections ? $definition.inspections[$artifact] : $null
      if ($inspection.requiresLayoutToken -and $inspection.requiresLayoutToken -cne $Probe.Context) { throw 'The dispatcher lost the probed layout.' }
      if ($inspection.selectedChild) {
        $childPath = (New-Item -ItemType File -Path (Join-Path $Options.Root $inspection.selectedChild) -Force).FullName
        $child = Invoke-InstallerFamilyOperation -Path $childPath -Family embedded -Registry $Options.Registry -Options $Options
        return @{ nestedFamily = $child.Family; selectedChild = [IO.Path]::GetFileName($childPath) }
      }
      return $inspection
    }.GetNewClosure()
  }
  @{ Id = $id; Aliases = @(); Probe = $probe; Operations = $operations }
}

$registry = New-InstallerFamilyRegistry -Plugin $plugins
$options = @{ Trace = $trace; Registry = $registry; Root = $Directory }
$inputFile = (New-Item -ItemType File -Path (Join-Path $Directory $Request.artifact) -Force).FullName
$destination = (New-Item -ItemType Directory -Path (Join-Path $Directory 'expanded') -Force).FullName
$options.DestinationPath = $destination
$argsByName = @{ Path = $inputFile; Operation = $Request.operation; Registry = $registry; Options = $options }
if ($Request.family) { $argsByName.Family = $Request.family }
$reply = Invoke-InstallerFamilyOperation @argsByName
$observed = @{
  outerFamily = $reply.Family; applicability = $reply.Applicability; diagnosticKind = $reply.DiagnosticKind
  candidateSet = $reply.Candidates; inspectCalls = $trace.Inspections.Count; outerLayoutDecodes = $trace.LayoutDecodes
  unrelatedCalls = @(($trace.Probes + $trace.Inspections) | Where-Object { $_ -ne $Request.family }).Count
  outputFiles    = @(Get-ChildItem -LiteralPath $destination -File -Recurse | ForEach-Object Name)
}
if ($reply.Result -is [Collections.IDictionary]) { $observed += $reply.Result }
return $observed
