# NSIS registry fork experiment

This Windows conformance experiment exports the NSIS plugin into a fresh evidence directory and modifies only that copy. It calls the actual `Get-NSISInfo` parser with cached inputs. It does not install anything or alter the production parser, worker, or plugin recipes.

```powershell
pwsh -NoProfile -NonInteractive -File Conformance/installer/experiments/nsis-registry-cow/Measure-RegistryCow.ps1 -ObservedAdmission
```

The runner reuses the fixture catalog, fixture hash checks, plugin exporter, and the process sampling approach of the previous NSIS replay experiments. It compares against an untouched export and runs the two instrumented modes in opposite orders across rounds. DBeaver is unscoped; Tencent receives an explicit empty, complete modeled filesystem. The runner also checks BongoCat and AList against the untouched export. The sibling check exercises the actual simulator's registry functions with a small synthetic state.

## Fork and mutation

Eager mode retains the original deep branch copier. Copy-on-write mode shares only the registry root at fork; all other state, including metadata and ordered registry write logs, still uses the original copier. The first write to any shared root, hive, or key clones only the affected path. A shallow clone marks the child tables it retained so a later write cannot mutate a sibling's copy. The original `Hashtable.Clone()` preserves the comparer. The marks are weak and conservative: a table may still be copied after its last sibling is gone.

Set, remove, and plug-in create-key call the detach hook before changing a table. Lexical target reset detaches a shared root before clearing it. The merge still assigns the parser's fresh common-map result without sharing or changing its treatment of empty keys. The experiment counts skipped eager copies, writer operations that detach at least one table, and individual root, hive, and key clones.

Registry enumeration is order-sensitive because `Hashtable.Clone()` can change bucket order. By default the opcode guard keeps eager copies if an inspection contains a registry enumeration opcode. `-ObservedAdmission` first runs an eager inspection. Only an exact fixture/options pair that did not enumerate after its first fork may bypass that guard. An unexpected enumeration after sharing aborts the candidate, and the output parity gate still applies. This admission is specific to the experiment and is not a proposed production policy.

## Measurements

Every instrumented process measures its first call and repeat calls in the same imported session. `ParseMs` and process-wide managed allocation cover only `Get-NSISInfo`; import time is separate. After each call the parent samples Windows peak resident memory, peak private commit, and CPU while the child is paused on stdin. Cold peaks cover process startup and the first call. Warm peaks are lifetime high-water marks and do not reset between calls. Final output serialization is outside the parse measurements, and full JSON including array order is compared against stock.

Run provenance, full results, per-call measurements, and sibling-test counts are saved under `Sandbox/Evidence/nsis-native-experiments/registry-cow`. Shared workstation load is not controlled.
