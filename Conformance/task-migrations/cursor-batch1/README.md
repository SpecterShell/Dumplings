# Previous cursor batch 1

The scan started with task references to previous versions and explicit no-update responses. A previous version used only in a comparison, release-note lookup, or redirect check does not make the source cursor-dependent. A request field named `currentVersion` is not enough either. The task needs a recognizable no-update result and a way to verify which release the next response describes.

| Source | Decision |
| --- | --- |
| [CatPaw](../../../Tasks/Meituan.CatPaw/Script.ps1) | Migrated. The stable x64 request puts the source version in `ide-version` and recognizes HTTP 204. The [2026.9.1](../../../Tasks/Meituan.CatPaw/Log_20260827T134218Z.yaml) and [2026.9.2](../../../Tasks/Meituan.CatPaw/Log_20260917T140617Z.yaml) logs record full installer URLs under their own version directories. |
| [GlassWire](../../../Tasks/GlassWire.GlassWire/Script.ps1) | Migrated. The `FULL` request sends the source version as `v`; status `0` means no update. The [3.7.880 log](../../../Tasks/GlassWire.GlassWire/Log_20251007T080934Z.yaml) shows the versioned full installer. The existing installer download and changelog lookup still run for the selected candidate. The changelog must name that exact version. |
| [Frhelper](../../../Tasks/%23EuSoft.Frhelper/Script.ps1), Dehelper, Eshelper, Eudic | Deferred. These are separate product keys on one API, with a distinct catalog per provider. The scripts treat any string response as no update. Frhelper, Dehelper, and Eshelper use the URL build as their source cursor but key `Releases.yaml` by the executable's three-part version. Eudic keys it by the API version. Providers intentionally process rollback metadata, and [consumers](../../../Tasks/EuSoft.Frhelper/Script.ps1) join on the version read from a separate installer. Capture the exact no-update body for each product and replay the catalog and consumer together before changing these providers. |
| [8x8](../../../Tasks/8x8.Work/Script.ps1), [OOMOL](../../../Tasks/OOMOL.OOMOLStudio/Script.ps1), [YY](../../../Tasks/YY.YY/Script.ps1) | Deferred. Their cursor is `FullVersion`, `VersionHash`, or `UniVer`, respectively. The legacy history helper returns `Version`, which is not a usable substitute. 8x8 is a good next candidate once previous-cursor lookup can recover its exact stored field. |
| [Backyard AI](../../../Tasks/AhoyLabs.BackyardAI/Script.ps1), [LastPass](../../../Tasks/LastPass.LastPass/Script.ps1), [TabTin](../../../Tasks/TabTin.TabTin/Script.ps1) | Deferred. Backyard AI and LastPass store mutable installer URLs. TabTin stores signed artifact URLs with an expiry. A future migration needs version-specific artifact evidence or a verified fresh lookup. |
| [Huawei Cloud Meeting](../../../Tasks/Huawei.HuaweiCloudMeeting/Script.ps1), [Loomy](../../../Tasks/iFlytek.Loomy/Script.ps1), [3DF Zephyr Free](../../../Tasks/3Dflow.3DFZephyr.Free/Script.ps1) | Deferred. Their selected version depends on multiple regions, a second installer feed, or a separate cursor-sensitive notes call. Freeze both responses and prove they describe the same version before replaying them. |
| [OpenVPN Connect](../../../Tasks/OpenVPNTechnologies.OpenVPNConnect/Script.ps1), [Wing](../../../Tasks/Wingware.Wing/Script.ps1), [PDQ Inventory](../../../Tasks/PDQ.PDQInventory/Script.ps1) | Deferred. OpenVPN treats every non-200 as no update, Wing treats any response without `NEWER:` that way, and PDQ Inventory has no cursor-dependent no-update branch in its script. The task code alone does not establish a safe replay trigger. |

## Offline replay

The tests copy the actual tasks to disposable directories. Frozen requests use release versions and installer names from task history where available. The HTTP responses, changelog excerpts and installer bytes are synthetic. The replay checks the dry manifest's exact version, installer URL, architecture, scope, type, digest and metadata. The write-only case reloads a numbered snapshot, then verifies that a forced dry replay leaves every task YAML file unchanged.

```powershell
$config = New-PesterConfiguration
$config.Run.Path = './Conformance/task-migrations/cursor-batch1'
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```
