# SPDX-License-Identifier: MIT
param ([Collections.IDictionary]$Context)

$Global:DumplingsSessionStorage['ProfileOrdinal'] = 0
@{
  Worker = $Context.WorkerName; Process = $PID; Runspace = [runspace]::DefaultRunspace.InstanceId
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Context.OutputPath "worker-$($Context.WorkerId).json")
$Global:WorkerProfilePages = Join-Path $Context.RootPath 'pages'
[Globalization.CultureInfo]::CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('en-US')

function Set-ProfileDouble ($Export, $Name, [scriptblock]$Value) {
  & (Get-Command $Export -ErrorAction Stop).Module {
    param($Name, $Value)
    Set-Item -Path "Function:script:$Name" -Value $Value
  } $Name $Value
}

$Global:WinGetUserAgent = $Context.Preference['ProfileUserAgent']
Set-ProfileDouble Get-PackageTaskInstallerUpdate Get-WinGetWinINetResponseHeader {
  param ([uri]$Uri, [string]$Method, [string]$UserAgent)
  $fixture = $Global:WorkerProfileFixture
  if ($fixture.Kind -cne 'Validator' -or $Uri.AbsoluteUri -cne $fixture.Url -or $Method -cne 'GET' -or $UserAgent -cne $fixture.UserAgent) {
    $Global:WorkerProfileIo.Add('Unexpected probe')
    throw "Unexpected validator request: $Method $Uri"
  }
  $Global:WorkerProfileIo.Add('ETag fixture')
  @{ StatusCode = 200; Headers = @{ ETag = $fixture.ETag }; RequestUri = $Uri.AbsoluteUri }
}
Set-ProfileDouble Get-PackageTaskInstallerUpdate Invoke-WinGetInstallerDownload { $Global:WorkerProfileIo.Add('Unexpected download'); throw 'Tracking must use its cached ETag.' }
Set-ProfileDouble Update-WinGetManifest Invoke-WinGetInstallerDownload { $Global:WorkerProfileIo.Add('Unexpected download'); throw 'Manifest update must use a local file.' }
Set-ProfileDouble Update-WinGetManifest Get-WebResponseHeader { $Global:WorkerProfileIo.Add('Unexpected date lookup'); throw 'The release date must come from fixtures.' }
Set-ProfileDouble Update-WinGetManifest Get-Date { [datetime]'2026-01-15' }
Set-ProfileDouble Register-PackageTaskCachedInstallerSignature Get-InstallerSignatureObservation {
  [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
}
Set-ProfileDouble Send-WinGetManifest Get-WinGetGitHubApiTokenUser { @{ login = 'offline' } }
Set-ProfileDouble Send-WinGetManifest Get-WinGetGitHubBranch { $Global:WorkerProfileIo.Add('Unexpected remote repository'); throw 'Use local reference manifests.' }

function global:Invoke-WebRequest {
  [CmdletBinding()]
  param ([Parameter(Mandatory)][uri]$Uri)
  $page = switch -CaseSensitive ($Uri.AbsoluteUri) {
    'https://www.hp.com/us-en/solutions/client-management-solutions/download.html' { 'download' }
    'https://developers.hp.com/hp-client-management/doc/changelog' { 'changelog' }
  }
  if ($Global:WorkerProfileFixture.Kind -cne 'HTML' -or !$page) {
    $Global:WorkerProfileIo.Add('Unexpected HTML request')
    throw "Unexpected HTML request: $Uri"
  }
  $Global:WorkerProfileIo.Add($page)
  $html = [IO.File]::ReadAllText((Join-Path $Global:WorkerProfilePages "$page.html"))
  $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::OK)
  $response.RequestMessage = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Uri)
  $response.Content = [Net.Http.StringContent]::new($html, [Text.Encoding]::UTF8, 'text/html')
  try { [Microsoft.PowerShell.Commands.BasicHtmlWebResponseObject]::new($response, [timespan]::FromSeconds(1), [Threading.CancellationToken]::None) }
  finally { $response.RequestMessage.Dispose(); $response.Dispose() }
}
