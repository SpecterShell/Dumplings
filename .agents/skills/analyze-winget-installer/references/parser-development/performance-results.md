# Measured parser optimization results

These examples explain decisions made during the December 2026 profiling work and represent fixture-specific observations (do not treat them as performance targets). Most paired runs used fresh PowerShell 7.6.10 processes on a shared Windows host. Use the [measurement procedure](performance-measurement.md) for new comparisons and check current source before reusing an old result.

Raw reports remain transient under `Sandbox/Evidence`. The report paths below identify the original local evidence and are not required by tests or plugin loading. Record a new baseline when those reports are unavailable.

## Inno descriptor expansion and retention

SoftPerfect Connection Emulator 1.9 exposed two independent costs. PowerShell member-binder rules retained one default type table per private runspace. Sharing read-only defaults kept rooted tables at 2 for calls 1, 32, and 128 (down from 2, 33, and 129). The final 32 post-GC managed readings stayed near 39.4 MiB. This fix did not reduce the roughly 193 MiB allocated per inspection.

Selecting a descriptor before expanding historical schemas then reduced mean adapter allocation from 192.50 to 54.90 MiB. Phase probes attributed import allocation of 147.9 MiB before and 8.3 MiB after. The comparison used five warmups and 128 measured calls in each stage, with diagnostic full GC after each call. Keep these retention runs separate from ordinary throughput claims.

See `inno-retention-dec04/summary.md`, `parser-memory-inno-clrmd/README.md`, and `inno-alloc-dec04/summary.md` under the evidence root. The catalog policy is described in the [development workflow](workflow.md#catalog-driven-versioned-formats).

## Inno segmented metadata decoding

On the same fixture, bounded header segments and typed sorting of file-record candidates reduced warm inspection allocation from 43.72 to 25.20 MiB. The complete adapter fell from 54.94 to 36.48 MiB per parse. Median adapter elapsed time in that 128-call comparison increased from 243 to 283 ms. Shorter reordered runs did not establish an end-to-end speedup, although a reused native-only reader improved.

Full metadata matched across current, historical ANSI, early, and preview Zstandard fixtures. The result supports the allocation change without supporting a general throughput claim. See `inno-inspection-dec04/summary.md`.

## Import-time descriptor audit

A static review of 33 non-Inno families found 13 that eagerly load a catalog. Astrum and DeployMaster build lookup maps and validate descriptors, Zero Install indexes resource names, and NSIS validates profiles. InstallShield already loads its release catalog on demand. Isolated catalog loading, indexing, and validation allocated about 2.0 MiB for DeployMaster and 2.5 MiB for Astrum. These measurements did not justify prioritizing lazy imports over the much larger inspection costs.

## DeployMaster candidate scanning

For the pinned DeployMaster 7.1.1 `SetupDeployMasterDemo.exe`, the filename-block scan accounted for 97% of file-table allocation. Reading candidate headers from the existing metadata buffer reduced median warm `Get-DeployMasterInfo` allocation from 4,556 to 300 MiB and elapsed time from 6.26 to 1.53 seconds. The comparison used four baseline and two final warm samples with the same Toolkit.

Family import stayed near 12 MiB and process peak working set near 300 MiB. Five media covering current, historical, classic, and controlled layouts preserved values and array order. Four produced byte-identical JSON. The classic 2.5.3 fixture differed only in object-key order. The original check passed 40 parser tests and 10 standalone stage tests. This did not establish a lower worker memory requirement.

## NSIS bounded string-table scanning

Unity Editor's 3,696,796,104-byte installer exercised large layout selection and plain-string collection. Scanning the already bounded string table with the managed reader reduced warm inspection allocation from 1,381.1 to 832.1 MiB. Plain-string collection fell from about 433 to 9 MiB in a separate phase probe. Inspection peak working set stayed near 418 MiB.

Selected extraction allocated less but its measured working-set peak increased. BongoCat still spent about 775 MiB in initializer simulation, so the string-table improvement did not solve its largest cost. Preserve that distinction when choosing the next optimization. See `parser-memory-20261205/summary.md`.

## CreateInstall typed continuation history

On the official 8.11.2 builder, PowerShell enumeration and concatenation of LZGE history dominated selected-payload allocation. Retaining the typed prefix and copying only the required tail reduced whole-inspection allocation from 1,560.50 to 516.97 MiB and elapsed time from 4.06 to 2.81 seconds. The selected-payload phase fell from 1,156.76 to 112.92 MiB. Observed process peak working set fell from 456.2 to 342.9 MiB.

Balabolka remained near 613 MiB cumulative allocation in this paired run. Eighteen complete metadata pairs and 870 extraction records matched. Its full extraction still failed with the same pre-existing LZGE error after the same 173 files, while selected extraction succeeded. Keep that unresolved format issue separate from this allocation fix. See `parser-batch-20261205/createinstall/summary.md`.

## Shared association and MSI lookup indexes

The shared association helper repeatedly scanned 718 normalized rows for 141 extensions in TI Connect. An operation-local index preserved the original regex checks, source ordering, and duplicate evidence. Full Wise-plus-MSI warm inspection allocation fell from about 1,210 to 158 MiB. Post-GC heap and process peaks stayed similar. Full inspection JSON was byte-identical. See `parser-row-next-20261205/wise/toolkit/summary.md`.

MSI batch string-pool writing made a different tradeoff. An index of the already-searched source prefix reduced 8,192 distinct updates from 9,439 to 50 ms while adding about 5 MiB of allocation. It preserved first IDs, holes, decoded aliases, and all 15 paired output hashes. Independent Windows Installer queries checked the written rows. A repeated single-value batch did not benefit. See `msi-batch-20261205/pool/summary.md`.

## Results that limit the recommendation

AKInstaller's managed fixed-key RC4 cell transform reduced warm allocation from 791.5 to 523.0 MiB. Its timing ranges overlapped, and peak working set stayed near 300 MiB. This justified less allocation without a claimed speedup. See `parser-profile-next-20261205/summary.md`.

A sequential MicaSetup archive probe improved an older multi-member extraction but did not help the modern single-member case, whose decoder allocated about 834 MiB. The probe also touched unselected entries, so it was not promoted unchanged. Moving output to disk would not remove that decoder work. See `parser-memory-20261205/summary.md`.

A 34-family sweep observed a highest working set of 427.6 MiB with one pinned fixture, one cold inspection, and one warm inspection per fresh process. It did not establish a 512 MiB cap for historical formats, full extraction, reused workers, or concurrency. A cleared result weak reference also did not prove every runtime cache was bounded.

Burn cleanup reduced leftover scratch from 9,963,444 bytes to zero after two inspections with byte-identical metadata. The fix closed an owned cabinet before deletion. Caller-supplied cabinets and returned live payload objects retained their documented ownership. Disk cleanup is a separate result from managed-memory reduction. See `msi-growth-20261205/burn-cleanup/summary.md`.
