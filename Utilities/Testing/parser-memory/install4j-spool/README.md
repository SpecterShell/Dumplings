# Install4j 13.2 solid extraction

The pinned official 13.2 x64 fixture uses the `LzmaZipContent` route. Its `0.dat` starts at byte 59,795,024, occupies 109,443,373 bytes, and declares a 148,477,052-byte ZIP and an 8 MiB LZMA dictionary. The benchmark selects only `extensions/README.txt` (545 bytes). Every request checks the returned file count, relative path, length, and SHA-256 against [Fixture.psd1](Fixture.psd1).

## What the two arms do

[Stock](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Install4j/Libraries/Installers/Install4j.psm1#L1139) already streams the bounded LZMA input into a private disk-backed ZIP per request. It opens the ZIP with random access to extract the selected member and deletes its spool. A one-member request therefore still decodes the whole archive.

Shared uses a separately staged copy of the same parser. The first request decodes once into a bounded scratch file and publishes it after checking its length. Other requests on the same pinned input wait for that archive, then open independent read handles and run the same member selection. The controller owns scratch and deletes the archive after the batch. The stock decoder call, compressed-range validation, header and expansion limits, and output selection are unchanged. The variant is scoped to this pinned fixture and batch; it is not a cache for arbitrary paths or installer identities.

Each arm runs in a fresh PowerShell process with its own temporary directory. A matched inspection warms the module and input before timing. One or four workers start together, each invoking the standalone expansion callback. Batch wall time includes thread and descriptor setup, decode, file selection, hashing the small output, and cleanup. It covers the shared spool's first decode, with no spool reused between batches. Each request uses a 192 MiB expanded-archive limit. The benchmark does not run an installer or payload.

The parent samples process private bytes, working set, and the sum of on-disk scratch file lengths. Sampled peaks are lower bounds. Scratch bytes record logical file lengths (separate from physical device writes or Windows filesystem cache residency). The logical total decoded bytes written also follows from the verified archive length and spool count. Warm input caching, machine load, and polling jitter can affect timings and observed peaks.

## Results

Three alternating repetitions per arm on Windows with PowerShell 7.6.10 and .NET 10.0.15. Values below are medians; elapsed ranges are in parentheses. The observed median sampling interval was 62 ms, with one gap of 208 ms.

| Concurrent requests | Spool | Batch seconds | Peak private MiB | Peak scratch MiB | Logical spool MiB written |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Stock | 10.32 (10.27 to 11.26) | 143.92 | 141.60 | 141.60 |
| 1 | Shared | 10.36 (10.03 to 10.76) | 143.48 | 141.60 | 141.60 |
| 4 | Stock | 11.96 (11.95 to 14.25) | 195.11 | 566.40 | 566.40 |
| 4 | Shared | 11.07 (10.73 to 11.44) | 173.59 | 141.60 | 141.60 |

All 30 outputs matched the pinned SHA-256 and all batches left zero spool files. With four requests, shared scratch fell by 75%, peak private bytes by 11%, and wall time by 7% at the median. Cumulative managed allocation fell from about 13.30 GiB to 3.49 GiB across the batch. That figure reflects allocation churn and does not measure simultaneous live memory.

The single-request control showed no material difference. The gain comes from avoiding repeated decoding of the same archive while keeping the existing disk-backed approach. This result does not apply to a batch of distinct installers, and it does not justify a persistent cache. Raw samples and checks are under `Sandbox/Evidence/install4j-spool/matrix`.

## Run

From the repository root on Windows with PowerShell 7.4 or later and the fixture already in the durable cache:

```powershell
$bench = './Utilities/Testing/parser-memory/install4j-spool'
$run = './Sandbox/Evidence/install4j-spool/replay'
& "$bench/Measure-Install4jSpool.ps1" -OutputDirectory $run -Concurrency 1,4 -Repeats 3
& "$bench/Get-Install4jSpoolSummary.ps1" -RunDirectory $run
```

Use a fresh output directory. The driver alternates arm order across repetitions, verifies the two staged trees differ only in the Install4j parser, and stores per-process traces, output hashes, and the staged parser hashes. The summary validates all saved payloads again.
