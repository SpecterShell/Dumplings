#Requires -Version 7.4

function Get-YearCases {
  # Flags and effects are independent legacy assertions, not derived from the proposal.
  @{ Id = 'new'; Version = '2026.2'; Flags = 'New'; Write = $true }
  @{ Id = 'same-hash'; Prior = '2025.1'; Version = '2026.2'; SameHash = $true; Flags = '' }
  @{ Id = 'updated-current'; Prior = '2025.1'; Version = '2025.2'; Publish = $true; Write = $true; Flags = 'Updated' }
  @{ Id = 'updated-new-year'; Prior = '2025.2'; Version = '2026.2'; Publish = $true; Write = $true; Flags = 'Updated|Changed'; ChangedUrl = $true }
  @{ Id = 'archived-rollback'; Prior = '2026.2'; Version = '2024.2'; Publish = $true; Write = $true; Flags = 'Rollbacked'; ChangedUrl = $true }
  @{ Id = 'rebuild'; Prior = '2025.2'; Version = '2025.2'; Publish = $true; Write = $true; Rebuild = $true; Flags = '' }
  @{ Id = 'rebuild-url'; Prior = '2025.2'; Version = '2025.2'; Publish = $true; Write = $true; Rebuild = $true; ChangedUrl = $true; Flags = 'Changed' }
  @{ Id = 'rebuild-renamed'; Prior = '2026.2'; Version = '2026.2'; Publish = $true; Write = $true; Rebuild = $true; Flags = '' }
  @{ Id = 'force-same-hash'; Prior = '2027.2'; Version = '2026.2'; SameHash = $true; Force = $true; Publish = $true; Write = $true; Flags = '' }
  @{ Id = 'force-present-false'; Prior = '2025.2'; Version = '2026.2'; SameHash = $true; Force = $false; Publish = $true; Write = $true; Flags = '' }
  @{ Id = 'force-new'; Version = '2026.2'; Force = $true; Publish = $true; Write = $true; Flags = 'New' }
  @{ Id = 'invalid-version'; Prior = '2025.2'; Version = ''; Error = 'The current state has an invalid version'; Flags = '' }
  @{ Id = 'no-write'; Prior = '2025.2'; Version = '2026.2'; Publish = $true; Write = $true; NoWrite = $true; Flags = 'Updated' }
  @{ Id = 'no-message'; Prior = '2025.2'; Version = '2026.2'; Publish = $true; Write = $true; NoMessage = $true; Flags = 'Updated' }
  @{ Id = 'no-submit'; Prior = '2025.2'; Version = '2026.2'; Publish = $true; Write = $true; NoSubmit = $true; Flags = 'Updated' }
  @{ Id = 'all-disabled'; Prior = '2025.2'; Version = '2026.2'; Publish = $true; Write = $true; NoWrite = $true; NoMessage = $true; NoSubmit = $true; Flags = 'Updated' }
}
