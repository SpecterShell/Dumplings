# Post-check fallback replay

Run `pwsh -NoProfile -File ./Conformance/task-migrations/custom-fallback/Verify.ps1` from the repository root in a fresh process. Results go to `Sandbox/Evidence/custom-fallback`.

The fixture reads the immutable `custom-branch-review/before` catalog and checks its SHA256 values. Inventory labels are descriptive only. AST checks require one nonterminal regex switch, the version-movement predicate, no default, an early return and a later hash comparison. The four qualified live scripts must equal either their frozen source or the exact proposed rewrite.

Adobe.CreativeCloud and Xink.XinkClientAD share the plain hash lifecycle. CitroLabs.EgoLite and Corsair.iCUE.5 share the ETag and hash lifecycle, including the actual task-local installer reader. Each distinct lifecycle runs once. Sources are read from the frozen tree rather than duplicated here.

The fixture reuses `custom-single/Replay.ps1` and its real PackageTask recorder. It supplies pre-discovered state and replaces download and hash boundaries with synthetic observations. Ordered effects, status, logs, message payloads, action-time state, cache entries, final state and errors must match before and after. Fourteen plain-hash cases and sixteen ETag cases cover version movement, force, new state, unchanged and changed hashes, ignored hashes behind unchanged ETags, ETag history, disabled effects, version-only comparison and validation failures. ETag cases also cover download and hashing failures. Eleven mutations check that the recorder detects dropped returns, missing FollowLog or RecordCheck, missing IgnorePRCheck, inverted hash decisions and lost ETag history.

Autodesk.Fusion, DeepL.DeepL, ItchIo.Itch and NordSecurity.NordLayerBrowser remain unchanged because their source-specific metadata callbacks lack fixtures. Discovery, real installer parsing, manifest generation, persisted state files, live networking and external delivery are outside this replay. The dry recorder observes submission intent rather than generating manifests. This fixture cannot establish equivalence for an arbitrary source change.
