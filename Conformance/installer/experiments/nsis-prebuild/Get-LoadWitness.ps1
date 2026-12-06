# SPDX-License-Identifier: MIT

function Get-LoadWitness {
  $Types = [ordered]@{ InstallerInfrastructure = 'Dumplings.InstallerInfrastructure.BinaryIO' }
  foreach ($Name in 'NsisBZip2Stream', 'NsisLz4BlockDecoder', 'NsisSegmentedReadStream', 'NsisStringReader', 'NsisBranchCopy', 'NsisEntryBatch', 'NsisFileFact') {
    $Types[$Name] = "Dumplings.InstallerParsers.NSIS.$Name"
  }
  foreach ($Pair in $Types.GetEnumerator()) {
    $Type = ([System.Management.Automation.PSTypeName]$Pair.Value).Type
    if (!$Type) { continue }
    $Assembly = $Type.Assembly
    $Debug = $Assembly.GetCustomAttributes([Diagnostics.DebuggableAttribute], $false) | Select-Object -First 1
    [ordered]@{
      Helper = $Pair.Key; Location = $Assembly.Location; Mvid = $Assembly.ManifestModule.ModuleVersionId.ToString()
      DebugFlags           = @(if ($Debug) { $Debug.DebuggingFlags.ToString() })
      JitOptimizerDisabled = [bool]($Debug -and $Debug.IsJITOptimizerDisabled)
    }
  }
}
