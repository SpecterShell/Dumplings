function Get-PrismReleaseValueType {
  param ($Value, [string]$Path, [Collections.Specialized.OrderedDictionary]$Types)

  $Types[$Path] = if ($null -ne $Value) { $Value.GetType().FullName }
  if ($Value -is [datetime]) {
    $Types["$Path.Kind"] = $Value.Kind.ToString()
  } elseif ($Value -is [array]) {
    for ($i = 0; $i -lt $Value.Length; $i++) {
      Get-PrismReleaseValueType $Value[$i] "$Path[$i]" $Types
    }
  } elseif ($Value -is [pscustomobject]) {
    foreach ($Property in $Value.PSObject.Properties) {
      Get-PrismReleaseValueType $Property.Value "$Path.$($Property.Name)" $Types
    }
  }
}

function Get-PrismReleaseObservation {
  param ([Parameter(Mandatory)]$Release)

  $Types = [ordered]@{}
  Get-PrismReleaseValueType $Release '$' $Types
  [ordered]@{ value = $Release; types = $Types }
}
