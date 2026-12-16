param($Context)

$Export_JetBrainsApps = [ordered]@{}

$Context.Config.Products.GetEnumerator() |
  # Map
  ForEach-Object -Process { foreach ($Type in $_.Value) { @{ Code = $_.Name; Type = $Type } } } |
  # Shuffle
  Group-Object -Property { $_.Type } |
  # Reduce
  ForEach-Object -Process {
    $Object1 = Invoke-RestMethod -Uri "https://data.services.jetbrains.com/products/releases?latest=true&type=$($_.Name)&code=$($_.Group.Code -join ',')"
    foreach ($Code in $_.Group.Code) {
      if (-not $Export_JetBrainsApps.Contains($Code)) {
        $Export_JetBrainsApps[$Code] = [ordered]@{}
      }
      if ($Object1.$Code.Count -gt 0) {
        $Export_JetBrainsApps.$Code[$_.Name] = $Object1.$Code[0]
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No releases found for ${Code} ($($_.Name))"
      }
    }
  }

Publish-DumplingsTaskExport -Key 'JetBrainsApps' -Value $Export_JetBrainsApps