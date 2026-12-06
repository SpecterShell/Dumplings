param($Target, $Lookup, [string[]]$Fields)

& "$PSScriptRoot/../Redisant.Changelog/Read-ReleaseNotes.ps1" -Target $Target -Fields $Fields -PackageIdentifier 'Redisant.OPCUAClientSimulator' -ProductPath '/opcuaclient'
