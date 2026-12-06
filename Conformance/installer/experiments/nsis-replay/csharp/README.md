# C# NSIS state replay

This standalone .NET 10 console app replays state operations from a trace. It does not read or execute installers and has no package dependencies.

## Build

Run these commands from this directory. NativeAOT on Windows needs the Visual Studio C++ build tools and Windows SDK.

```powershell
dotnet publish -c Release -o bin/il
dotnet publish -c Release -r win-x64 -p:PublishAot=true -o bin/aot
dotnet publish -c Release -r win-x64 --self-contained false -p:PublishReadyToRun=true -o bin/r2r
& ./bin/il/NsisReplay.exe --self-test
```

## Replay

```text
NsisReplay <tracePath> <eager|shared> <repeatCount> <outputPath>
```

Use UTF-8 without a BOM, with tab-separated fields, LF or CRLF input lines, and decimal unsigned 64-bit operands written with ASCII digits. The initial live state `0` is empty. A final `END` line is optional and is not counted as an event.

| Operation | Operands | Effect |
| --- | --- | --- |
| `N` | `id` | Create a new empty state. |
| `F` | `child parent` | Fork a new state from the current parent. Later writes and deletes are independent. |
| `W` | `state key value` | Set a key. |
| `D` | `state key` | Delete a key if present. |
| `M` | `target source1 source2 ...` | Replace the live target with a fresh map containing keys present with the same value in every source. Consume each source except the target. |

A merge reads all its inputs before consuming any. The target may be a source, and repeated references to the same source are allowed. Missing keys are not values. Consumed state IDs can be used again by `N` or `F`. Invalid encoding, malformed instructions, and unknown or already-live IDs where inappropriate cause a nonzero exit before output is opened.

Eager mode copies the flat map at every fork. Shared mode keeps a base dictionary and a branch-local override dictionary, using null overrides as deletion tombstones. A fork with overrides creates one flat snapshot for the parent and child. A fork without overrides reuses the base. Both modes enumerate the first merge source and check each candidate against the other sources.

The trace is loaded and validated once. After running it `repeatCount` times, the output file contains only the last run: one `M` row per merge in trace order followed by one `S` row per surviving state in numeric order. Each row starts with its marker, a tab and the state ID, then has a tab and `key=value` per key in numeric order. Empty maps still have a row. Output uses ASCII bytes with LF line endings and no BOM.

On success, stdout contains one compact JSON line with `Runs`, per-run `Events`, and total `KernelMs`. Kernel time excludes trace loading, output opening and closing, canonical formatting, and output writes. Earlier runs do not produce merge lines. The last run writes them directly to the output stream.

When `DUMPLINGS_BENCH_WAIT=1`, the process closes the result file, writes and flushes the metrics line, then reads one stdin line before exiting. The measurement harness can sample the still-live process at that point. There is no wait on ordinary runs or on rejected input.
