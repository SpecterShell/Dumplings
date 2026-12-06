# Repository-standard PSScriptAnalyzer settings for Dumplings (PowerShell 7.4+ and 7.6).
# Usage:
#   Invoke-ScriptAnalyzer -Path Core/Libraries/Host.psm1 -Settings ./Utilities/Testing/PSScriptAnalyzerSettings.psd1
@{
  Severity     = @('Error', 'Warning')
  ExcludeRules = @(
    # .editorconfig mandates UTF-8 without BOM across the repository.
    'PSUseBOMForUnicodeEncodedFile'

    # Write-Log and diagnostic harnesses intentionally emit styled host output without polluting the data pipeline.
    'PSAvoidUsingWriteHost'

    # Write-Log is the established runner logging command exported by Core/Libraries/Logging.psm1.
    'PSAvoidOverwritingBuiltInCmdlets'

    # Core runner globals ($Global:DumplingsRoot, DumplingsPreference, DumplingsSecret, DumplingsStorage,
    # DumplingsSessionStorage, DumplingsCache, DumplingsOutput, DumplingsLogIdentifier) are explicit contracts.
    'PSAvoidGlobalVars'

    # Internal and factory helpers (New-*, Set-*, Start-*, Clear-*) operate on explicit in-memory state or caller paths.
    'PSUseShouldProcessForStateChangingFunctions'

    # [ArgumentCompleter] callbacks, Pester scriptblocks, and hook signatures intentionally ignore unused parameters.
    'PSReviewUnusedParameter'

    # Start-ThreadJob passes explicit -ArgumentList + param(...) instead of $using: for runspace isolation.
    'PSUseUsingScopeModifierInNewRunspaces'

    # Pester BeforeAll/BeforeEach blocks and script-scoped module variables trigger false positives.
    'PSUseDeclaredVarsMoreThanAssignments'
  )
}
