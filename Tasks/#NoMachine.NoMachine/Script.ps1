$WebSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
$null = Invoke-WebRequest -Uri 'https://downloads.nomachine.com/' -WebSession $WebSession
$Cookies = @(
  foreach ($Cookie in $WebSession.Cookies.GetAllCookies()) {
    [ordered]@{
      Name     = [string]$Cookie.Name
      Value    = [string]$Cookie.Value
      Path     = [string]$Cookie.Path
      Domain   = [string]$Cookie.Domain
      Secure   = [bool]$Cookie.Secure
      HttpOnly = [bool]$Cookie.HttpOnly
      Expires  = if ($Cookie.Expires -ne [datetime]::MinValue) { $Cookie.Expires.ToUniversalTime() } else { $null }
    }
  }
)
Publish-DumplingsTaskExport -Key 'NoMachineSessionCookies' -Value $Cookies
