# x86
$Export_ArgenteX86 = Invoke-RestMethod -Uri 'https://argenteutilities.com/service/updates.php?hardware=1&arquitectura=X86&hardware=0000000000000000000000000000000000000000000000000000000000000000'
# x64
$Export_ArgenteX64 = Invoke-RestMethod -Uri 'https://argenteutilities.com/service/updates.php?hardware=1&arquitectura=X64&hardware=0000000000000000000000000000000000000000000000000000000000000000'
# arm64
$Export_ArgenteARM64 = Invoke-RestMethod -Uri 'https://argenteutilities.com/service/updates.php?hardware=1&arquitectura=ARM64&hardware=0000000000000000000000000000000000000000000000000000000000000000'
Publish-DumplingsTaskExport -Data ([ordered]@{
  ArgenteX86 = $Export_ArgenteX86
  ArgenteX64 = $Export_ArgenteX64
  ArgenteARM64 = $Export_ArgenteARM64
})