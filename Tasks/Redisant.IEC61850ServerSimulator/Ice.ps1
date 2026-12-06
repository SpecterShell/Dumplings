param($Target, $Lookup, [string[]]$Fields)

& "$PSScriptRoot/../Redisant.Changelog/Read-ReleaseNotes.ps1" -Target $Target -Fields $Fields -PackageIdentifier 'Redisant.IEC61850ServerSimulator' -ProductPath '/iec61850server'
