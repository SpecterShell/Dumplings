# SPDX-License-Identifier: GPL-3.0-or-later
param ($Simulation, [bool]$Cow, [bool]$ObservedEnumFree)

& $Simulation {
  param ([bool]$Cow, [bool]$ObservedEnumFree)

  function Assert ($Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
  }
  function New-State ($Entries) {
    [pscustomobject]@{
      Entries        = $Entries
      Registry       = [Collections.Hashtable]::new([StringComparer]::Ordinal)
      RegistryWrites = [Collections.Generic.List[object]]::new()
      Stack          = [Collections.Generic.List[string]]::new()
      Metadata       = [ordered]@{ RegistryValues = @{} }
    }
  }

  [Dumplings.InstallerParsers.NSIS.RegistryCow]::Reset()
  $Parent = New-State @()
  $Key = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\CowTest'
  $null = Add-NSISRegistryPluginWrite $Parent "HKCU\$Key" DisplayName Before REG_SZ
  $null = Add-NSISRegistryPluginWrite $Parent "HKCU\$Key" DisplayVersion 1 REG_SZ
  Set-NSISRegistryValue $Parent HKCU '' '' Default
  Set-NSISRegistryValue $Parent HKLM Unchanged Name Value
  $Left = Copy-NSISExecutionState $Parent
  $Right = Copy-NSISExecutionState $Parent
  Assert ([object]::ReferenceEquals($Parent.Registry, $Left.Registry) -eq $Cow) 'Unexpected initial fork ownership.'
  $null = Add-NSISRegistryPluginWrite $Left "HKCU\$Key" DisplayName Left REG_SZ
  Assert ($Parent.Metadata.DisplayName -ceq 'Before' -and $Right.Metadata.DisplayName -ceq 'Before') 'Metadata leaked between siblings.'
  Assert (($Left.RegistryWrites.Value -join ',') -ceq 'Before,1,Left' -and ($Right.RegistryWrites.Value -join ',') -ceq 'Before,1') 'Ordered write logs changed.'
  Assert ($Left.Registry.ContainsKey('HKCU') -and -not $Left.Registry.ContainsKey('hkcu')) 'The root comparer changed.'
  Assert ((Get-NSISRegistryValue $Left HKCU $Key.ToLowerInvariant() displayname) -ceq 'Left') 'The nested comparer changed.'
  if ($Cow) {
    Assert ([object]::ReferenceEquals($Parent.Registry.HKLM, $Left.Registry.HKLM)) 'An untouched hive was cloned.'
  }

  # Remove a name but retain its key; a blank name deletes the whole key, including the root-key case.
  Remove-NSISRegistryValue $Right HKCU $Key DisplayVersion
  Assert ($Right.Registry.HKCU.ContainsKey($Key) -and -not $Right.Registry.HKCU[$Key].ContainsKey('DisplayVersion')) 'Value removal lost its key.'
  Remove-NSISRegistryValue $Right HKCU '' ''
  Assert (-not $Right.Registry.HKCU.ContainsKey('') -and $Parent.Registry.HKCU[''][''] -ceq 'Default') 'Empty-key removal leaked.'
  Set-NSISRegistryValue $Parent HKCU $Key DisplayName Parent
  Assert ($Right.Registry.HKCU[$Key].DisplayName -ceq 'Before' -and $Left.Registry.HKCU[$Key].DisplayName -ceq 'Left') 'A parent write changed its branches.'

  $Creator = Copy-NSISExecutionState $Parent
  $Creator.Stack.Add('HKCU\NewEmpty')
  $null = Invoke-NSISRegistryPluginCall -State $Creator -FunctionName '_CreateKey'
  Assert ($Creator.Registry.HKCU.NewEmpty.Count -eq 0 -and -not $Parent.Registry.HKCU.ContainsKey('NewEmpty')) 'CreateKey leaked or did not create an empty key.'
  $Creator.Stack.Add('HKCU\NewEmpty')
  $null = Invoke-NSISRegistryPluginCall -State $Creator -FunctionName '_CreateKey'
  Assert (($Creator.Stack -join ',') -ceq '0,1') 'CreateKey return values changed.'
  $Merged = Get-NSISCommonBranchDictionary -Dictionary ([Collections.IDictionary[]]@($Parent.Registry, $Creator.Registry))
  Assert (-not $Merged.HKCU.ContainsKey('NewEmpty') -and $Merged.HKCU[$Key].DisplayName -ceq 'Parent') 'Common-map projection changed.'

  $Clear = Copy-NSISExecutionState $Creator
  Initialize-NSISTargetRegistryState $Clear
  Assert ($Clear.Registry.Count -eq 0 -and $Clear.RegistryWrites.Count -eq 0 -and $Creator.Registry.HKCU.ContainsKey('NewEmpty')) 'Lexical clear leaked.'
  Assert (-not $Clear.Metadata.WritesAppsAndFeaturesEntry -and $Creator.RegistryWrites.Count -eq 2) 'Clear changed a sibling write log.'

  $Enumerating = New-State @([pscustomobject]@{ Opcode = $Script:NSIS_OPCODE_ENUM_REG })
  Set-NSISRegistryValue $Enumerating HKCU Alpha a one
  Set-NSISRegistryValue $Enumerating HKCU Alpha z two
  $Guarded = Copy-NSISExecutionState $Enumerating
  $SameRegistry = [object]::ReferenceEquals($Guarded.Registry, $Enumerating.Registry)
  Assert ($SameRegistry -eq $ObservedEnumFree) 'Unexpected enumeration guard ownership.'
  if ($ObservedEnumFree) {
    $Rejected = $false
    try { $null = Get-NSISRegistryEnumerationValue $Guarded HKCU Alpha 0 $false } catch {
      $Rejected = $_.Exception.Message -like '*Registry enumeration after a shared fork*'
    }
    Assert $Rejected 'An unexpectedly executed enum read was not rejected.'
  }

  $Counts = [Dumplings.InstallerParsers.NSIS.RegistryCow]::Snapshot()
  Assert ($Counts.Forks -eq 5 -and $Counts.Creates -eq 1 -and $Counts.Clears -eq 1 -and $Counts.Removes -eq 2) 'A writer hook was not exercised.'
  if ($Cow) {
    $Skips = $ObservedEnumFree ? 5 : 4
    $GuardedForks = $ObservedEnumFree ? 0 : 1
    Assert ($Counts.SkippedCopies -eq $Skips -and $Counts.EnumGuardForks -eq $GuardedForks -and $Counts.Detaches -eq 5 -and $Counts.KeyClones -eq 3) 'Unexpected copy-on-write coverage.'
  } else {
    Assert ($Counts.EagerCopies -eq 5 -and $Counts.Detaches -eq 0) 'Eager control took a sharing path.'
  }
  $Counts
} $Cow $ObservedEnumFree
