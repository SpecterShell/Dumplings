param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://www.maicong.cn/mc/client/findByPage?page=second_client_driver').data.driver[1].content | ConvertFrom-Json

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.download_url
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'M HUB installer.exe' | Out-Host
      Join-Path $InstallerFileExtracted 'M HUB installer.exe' | Read-ProductVersionFromExe
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
