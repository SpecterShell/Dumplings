$Export_LocklizardApps = Invoke-RestMethod -Uri 'https://updates.locklizard.com/Update.inf' | ConvertFrom-Ini
Publish-DumplingsTaskExport -Key 'LocklizardApps' -Value $Export_LocklizardApps