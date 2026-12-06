# Parser performance

Read [measurement and retention](performance-measurement.md) before benchmarking and [measured results](performance-results.md) for examples from the plugin optimization work. Keep output, ownership, and failure behavior consistent with the [parser contracts](contracts.md).

## Choose the measured bottleneck

Separate plugin registration, module import, structural detection, catalog construction, metadata decoding, simulation, projection, payload selection, and payload reads. Measure a complete inspection separately from instrumented phases. Nested inclusive counters overlap and cannot be added together.

Fix repeated work and unnecessary materialization before translating a parser into another language. A lower allocation count can reduce GC work without changing peak RAM or elapsed time. Name the metric the change actually improves.

## Reuse bounded operation data

Create one context per top-level operation containing the opened source, PE layout, selected format descriptor, archive catalog, and decoded metadata needed by that operation. Reuse the MSI database, XML document, and file index across projected fields to avoid reopening, reparsing, recursively enumerating, or decompressing them. Keep this context private to the operation and dispose owned resources in `finally`.

Cache immutable format data separately from installer data. Select a catalog row before expanding its schemas. Resolve other rows only when needed, with separate tests that validate every descriptor. Give a parse a private copy when validation mutates the selected descriptor. Do not turn input streams, results, per-file buffers, or task contexts into static caches to avoid recomputation.

Profile catalog initialization before making it lazy. The [import-time audit](performance-results.md#import-time-descriptor-audit) found small catalog costs in Astrum and DeployMaster. Deferring that work would also defer validation failures. Inno's eager expansion of all historical descriptors was much more expensive and justified a different change.

## Keep binary data typed

Keep byte arrays and large record collections out of PowerShell pipelines in hot paths. An `if` expression or function return can enumerate bytes before argument conversion builds another array. Check the actual runtime type at the boundary. Preserve a `byte[]` as one value when required, and accumulate records in typed collections to avoid repeated array concatenation.

Read candidate headers directly from an existing bounded buffer. Do not allocate a new stream, reader, object projection, or byte slice for every possible filename or record offset. Reject malformed candidates before expensive decoding or ranking, while preserving candidate precedence and evidence order.

For an unknown decoded length, use bounded segments or an owned spool to avoid repeatedly growing a contiguous buffer and copying it again with `ToArray()`. Gather once only if the next consumer needs contiguous data. Enforce the total decoded-byte limit across all segments.

Retain only the decoder history the format requires. Pass the existing typed prefix to a decoder and copy the required tail directly into its next history buffer. Concatenating the full prefix and output before slicing the tail made CreateInstall's continuation path allocate far more than the decoder itself.

## Index repeated lookups

Build an operation-local lookup when the same table or evidence set is scanned for many keys. The shared registry-association path and MSI string-pool writer both benefited from replacing repeated full scans with a single index.

Preserve the original comparison rules, first-match precedence, duplicate handling, and source order. Keep the existing regex or encoding-aware check on indexed candidates when ordinal equality is not equivalent. An index may cost more allocation while greatly reducing time, as the MSI batch writer demonstrated. Skip it for a single lookup when construction costs more than the scan.

## Bound simulation state

Share read-only instructions, string tables, and decoded byte blocks between branches. At a fork, copy branch-owned mutable state without copying those read-only inputs. The NSIS managed branch copier follows this distinction. A shared reference must not let one branch alter another branch's variables, stack, registry writes, or evidence order. Copy-on-write storage needs explicit mutation boundaries and isolation tests before replacing those mutable copies.

Keep recursion, step, branch, stack, string, and output budgets explicit. An exhausted budget remains unresolved evidence. Do not prune a plausible branch or invent a terminal value to reach a memory target. Test branch isolation and ambiguous outcomes alongside allocation measurements.

## Move mechanical hot paths deliberately

Use C# for measured byte loops, string-table scans, candidate sorting, fixed transforms, and other bounded mechanical operations that PowerShell repeatedly adapts or materializes. Pass typed input and return detached records or a bounded result in one call. Leave format policy in the owning layer unless moving it also simplifies that boundary.

Prefer an existing managed reader, typed array sort, or span operation over a new engine. Keep callbacks into PowerShell out of per-byte and per-record loops. Reuse typed query plans where the API supports them, without retaining the source stream or previous rows. A wholesale rewrite, AOT build, or native-language port needs its own benchmark and maintenance justification.

## Separate selection from extraction

Measure catalog construction, filename selection, and payload reads independently. Match requested names against the catalog once and extract only selected members when the format permits it. Avoid full extraction merely to inspect a child executable's header or one configuration file.

Solid compression can require decoding preceding data even for one selected member. A sequential reader can also touch unselected entries and change error or limit behavior. Verify those semantics before replacing random-access extraction. The MicaSetup sequential probe helped an older multi-member case but did not improve its modern single-member case.

Use bounded disk spooling when a consumer needs seekability or a large decoded buffer is demonstrably resident. Record temporary disk peak and cleanup as well as RAM. Spooling does not remove decoder allocations or the need to decode preceding solid data. Close readers before deleting owned files, preserve caller-owned files, and remove partial output after truncation, checksum failure, or a byte-limit failure.

For remote metadata, follow the [partial-read workflow](../workflows/partial-reads.md). Bound range caches, measure transferred bytes and round trips, and compare results with full-file parsing. A supplied whole-file SHA-256 cannot authenticate partial bytes. Do not silently download the whole installer to make a partial-read benchmark pass.

## Verify lifetime and parity

Use [retention tests](performance-measurement.md#trace-retained-memory) to distinguish reusable runtime metadata from a graph retained per invocation. Runspace disposal alone did not release the Inno adapter's default type tables. Share read-only default type metadata only through the supported adapter contract and only when imports do not mutate it. Keep parser state and streams isolated.

Compare complete metadata, diagnostics, array order, selected payload hashes, and failure outcomes before accepting an optimization. Normalize only known scratch paths and genuinely unordered maps. Retain malformed-input checks, historical routes, and resource limits. A faster result with missing warnings or different branch selection is a behavior change.

Run the affected plugin and facade suites in fresh PowerShell 7.4 and 7.6 hosts. Use deterministic bounds and watchdogs in CI; avoid fragile timing thresholds. Record the fixture, source hashes, and workload limits with every performance claim.
