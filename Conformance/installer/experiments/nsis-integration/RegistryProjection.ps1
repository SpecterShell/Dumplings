# SPDX-License-Identifier: GPL-3.0-or-later
# This body is substituted only in a staged copy of Complete-NSISMetadata.
$ProjectionCount = $State.RegistryWrites.Count
$RootlessIdentity = [string[]]::new($ProjectionCount)
$FullIdentity = [string[]]::new($ProjectionCount)
$ShellContext = [bool[]]::new($ProjectionCount)
for ($ProjectionIndex = 0; $ProjectionIndex -lt $ProjectionCount; $ProjectionIndex++) {
  $Write = $State.RegistryWrites[$ProjectionIndex]
  $RootlessIdentity[$ProjectionIndex] = "$($Write.Key)`0$($Write.Name)`0$($Write.Type)"
  $FullIdentity[$ProjectionIndex] = "$($Write.Root)`0$($Write.Key)`0$($Write.Name)`0$($Write.Value)`0$($Write.Type)"
  $ShellContext[$ProjectionIndex] = $Write.Root -ceq 'SHCTX'
}
$Packed = [NsisIntegration.RegistryProjection]::Pack($RootlessIdentity, $FullIdentity, $ShellContext)
$Selected = [NsisIntegration.RegistryProjection]::__IMPLEMENTATION__($Packed)
$RegistryWrites = @(foreach ($ProjectionIndex in $Selected) { $State.RegistryWrites[$ProjectionIndex] })
$Script:IntegrationCalls++
$Script:IntegrationRows += $ProjectionCount
$Script:IntegrationKept += $Selected.Length
