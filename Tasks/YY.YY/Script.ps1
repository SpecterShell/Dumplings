param($Context)

$UniVer = $Context.LastState.Contains('UniVer') ? $Context.LastState.UniVer : '9000F002'
$Time = Get-Date -Format 'yyyyMMddHHmmss'
$Hash = [System.BitConverter]::ToString(
  [System.Security.Cryptography.MD5CryptoServiceProvider]::HashData(
    [System.Text.Encoding]::UTF8.GetBytes("pid=yy&sv=${UniVer}&t=${Time}&k=$($Global:DumplingsSecret.YYKey)")
  )
).Replace('-', '').ToLower()
$Object1 = Invoke-RestMethod -Uri "https://update.yy.com/check4update?pid=yy&t=${Time}&sv=${UniVer}&f=1&n=${Hash}" -StatusCodeVariable 'StatusCode'

if ($StatusCode -eq 204) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = Invoke-RestMethod -Uri "https://forceupdate.yy.com$(($Object1 | Split-LineEndings)[0])"

# Version
$Context.CurrentState.Version = $Object2.Product.Version.Dir

# UniVer
$Context.CurrentState.UniVer = $Object2.Product.Version.UniVer

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://yydl.yy.com/4/setup/YYSetup-$($Context.CurrentState.Version)-zh-CN.exe"
  ProductCode  = "YY$($Context.CurrentState.Version.Split('.')[0])"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri "https://forceupdate.yy.com/$($Object2.Product.Version.VersionNote)" | Read-ResponseContent

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object3 | Split-LineEndings | Select-Object -Skip 1 | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
