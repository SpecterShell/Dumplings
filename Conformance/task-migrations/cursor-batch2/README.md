# Previous cursor batch 2

Read-only probes on 2026-12-04 used the vendor endpoints already in the task scripts. The installer identity checks used bounded HTTP range reads and parsed PE resources in memory. They did not execute installers.

## EuSoft

The request is a GET to `https://api.frdic.com/api/v2/appsupport/checkversion` with `EudicUserAgent: /<product>/<cursor>//`. All four saved current cursors returned HTTP 204 with a zero-length body. The previous cursors returned HTTP 200 JSON.

| Product and request tag | Current / previous cursor | Version reported by the previous-cursor response | Join evidence |
| --- | --- | --- | --- |
| Eudic, `eusoft_eudic_en_win32` | `26.11.4` / `26.11.3` | `26.11.4`, dated November 24 | The update EXE and `eudic_win.exe` both report `26.11.4.0`. The [provider catalog](../../../Tasks/%23EuSoft.Eudic/Releases.yaml) has key `26.11.4` and the saved consumer matches its date and notes. Migrated. |
| Frhelper, `eusoft_maindb_fr_win32` | `20261111` / `20261007` | `20261111`, dated November 23 | The update EXE now reports `26.11.3.0`, while the [saved provider](../../../Tasks/%23EuSoft.Frhelper/Log_20261112T150844Z.yaml) recorded `26.11.2` and a November 12 release date. The live consumer EXE reports `26.11.4.0`. |
| Dehelper / Eshelper, `eusoft_maindb_de_win32` / `eusoft_maindb_es_win32` | `20261111` / `20261007` | `20261111`, dated November 23 | Both update EXEs now report `26.11.3.0` under cursor `20261111`. Each saved provider recorded `26.11.2`. Each saved consumer is `26.11.4.0`, absent from its catalog. |

An `invalid-cursor` control returned the same JSON offer for the three dictionary providers and a 204 for Eudic. A 204 is therefore used only after sending Eudic's validated dotted cursor. An unrelated 200 string is an error, not a replay trigger. For Frhelper, Dehelper, and Eshelper, an older request cursor does not recover an exact installer identity. The same update filename and cursor have covered different executable versions. Those providers and their consumers were left unchanged. A safe follow-up needs an immutable artifact or digest and a verified relationship between the updater and consumer installers.

## Other feeds

| Task | Read-only finding and decision |
| --- | --- |
| [8x8 Work](../../../Tasks/8x8.Work/Script.ps1) | The saved `FullVersion` `v8.38.5-1-g1e8aece4ec` returned 204. Its predecessor `v8.38.4-1-ga2a5f9b755` returned that full build, with `pub_date` of `11/9/26, 6:19 AM`. The [accepted state](../../../Tasks/8x8.Work/Log_20261109T063634Z.yaml) records the matching full EXE and MSI. Migrated using `FullVersion` rather than synthesizing a cursor from the WinGet version. |
| [OOMOL Studio](../../../Tasks/OOMOL.OOMOLStudio/Script.ps1) | The saved `VersionHash` for `1.6.0` returned 204. The previous hash returned `1.6.0` with the same build ID, installer URL and SHA-256 as the [accepted state](../../../Tasks/OOMOL.OOMOLStudio/Log_20260525T132319Z.yaml). Migrated. A same-version response with a different build ID or digest is rejected. |
| [Loomy](../../../Tasks/iFlytek.Loomy/Script.ps1) | The API offers `2.0.0` from `0.9.39` and returns `hasUpdate: false` from `2.0.0`. The linked `latest.yml` still describes `0.9.39`. The task currently takes the installer from the feed and notes from the API. Deferred because the two responses do not describe the same release. |
| [OpenVPN Connect](../../../Tasks/OpenVPNTechnologies.OpenVPNConnect/Script.ps1) | The saved `3.9.0` endpoint returned a 200 HTML page; the previous `3.8.0` endpoint returned an update document for `3.9.0`. The HTML response is not an established no-update marker. Deferred. |

## Offline replay

The tests run the actual task scripts against frozen input in temporary directories. They check the opaque legacy fields and recorded input cursors, installer variants, effective manifest versions, dates and hashes. The Eudic replay runs the unmodified consumer on the provider's catalog and checks the generated zh-CN locale. The fixture installers are synthetic, and no submission service is called.

```powershell
$config = New-PesterConfiguration
$config.Run.Path = './Conformance/task-migrations/cursor-batch2'
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```
