## Summary

Describe the change and why it is needed.

## Scope

- [ ] Root repository
- [ ] `Core` submodule
- [ ] `Modules/Dumplings.Plugins` submodule

## Checks

- [ ] `.\Utilities\Testing\Invoke-Regression.ps1 -Component Core -Offline`
- [ ] `.\Utilities\Testing\Invoke-Regression.ps1 -Component Plugins -Offline`
- [ ] `git diff --check` across affected repositories
