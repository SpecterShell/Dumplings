# NSIS saved output-directory experiment

## Why test the registers separately?

The [NSIS 3.10 compiler](https://github.com/NSIS-Dev/nsis/blob/dcc3cbce29f380c1883cbae7b2fb78b78132ee3c/Source/build.cpp#L335-L347) assigns distinct indexes to `OUTDIR` (22) and `_OUTDIR` (31). Recursive `File` [saves the current output directory once](https://github.com/NSIS-Dev/nsis/blob/dcc3cbce29f380c1883cbae7b2fb78b78132ee3c/Source/script.cpp#L5225-L5232), [uses the saved value to construct each child directory](https://github.com/NSIS-Dev/nsis/blob/dcc3cbce29f380c1883cbae7b2fb78b78132ee3c/Source/script.cpp#L5481-L5493), and [restores the output directory afterward](https://github.com/NSIS-Dev/nsis/blob/dcc3cbce29f380c1883cbae7b2fb78b78132ee3c/Source/script.cpp#L5301-L5307). The [runtime's flagged directory opcode](https://github.com/NSIS-Dev/nsis/blob/dcc3cbce29f380c1883cbae7b2fb78b78132ee3c/Source/exehead/exec.c#L405-L410) writes only the [active register](https://github.com/NSIS-Dev/nsis/blob/dcc3cbce29f380c1883cbae7b2fb78b78132ee3c/Source/exehead/state.h#L32-L37). The local fixture cache's NSISBI 3.12.3 `Include/nsDialogs.nsh:483` also uses `$_OUTDIR` as a standalone variable. Tencent is structurally NSIS 3 Unicode; its exact compiler version is unknown.

Tencent's decoded operands follow that sequence. Entry 1440 sets the active directory to `$_22_\nxui`; 1441 assigns `$OUTDIR` to 31; 1442, 1444 and 1446 set paths based on `$_OUTDIR` with suffixes `app`, `app\nxres`, and `app\nxres\res`. Entry 2954 restores `$_OUTDIR` with the same directory opcode. Mirroring each active write back into register 31 makes sibling operands concatenate instead of resolving from the saved base.

## Result

The private candidate removes only the implicit mirroring between 22 and 31. It leaves the existing `INSTDIR` seeding heuristic, opcode handlers, and static payload catalog intact. Both stages used the same Tencent 3.44.10.457 x64 fixture, empty complete virtual filesystem, and minimal state probe.

| Measurement | Baseline | Separate registers |
| --- | ---: | ---: |
| Present virtual files | 5,730 | 5,730 |
| Virtual filesystem records, including directories | 6,269 | 6,269 |
| Longest path in UTF-16 code units | 16,083 | 163 |
| Maximum path components | 1,620 | 9 |
| Maximum `nxres` components on one path | 305 | 1 |
| Parse time, two-sample midpoint | 47.47 s | 9.25 s |
| Managed allocation during parse | 6.50 GiB | 2.88 GiB |
| Peak process working set | 374.0 MiB | 315.4 MiB |
| Peak process private commit | 273.3 MiB | 215.0 MiB |

The candidate's 369 distinct paths relative to the `nxui\app\nxres` subtree all match the independent, read-only 7-Zip 26.06 listing. This includes `resources.fb` and the `res\drawable\add_meeting_btn_bkg.svg` member. The baseline had no files under that contiguous subtree. The full native JSON comparison checked all 52 public properties. Only `ExtractedFiles` changed: 5,334 distinct paths were replaced and the 5,730 leaf filenames, including duplicates and case, were identical. The decoded operand lists were byte-identical.

The two cold pairs ran in opposite order. Allocation and elapsed time cover the parser call; process peaks include import and startup but exclude the census and JSON serialization. The compressed native outputs, operand CSVs, path observations, raw timing samples, and comparison are under `Sandbox/Evidence/nsis-native-experiments/paths/tencent-ab`. This tests one modeled install, not the real installed root or behavior across other compiler generations.

## Reproduce

An independent member list can be prepared with `7z l -slt -sccUTF-8 <fixture>` by taking the `Path = ` values below the member separator. It is a research input, not a parser dependency. The saved list is `Sandbox/Evidence/nsis-native-experiments/paths/tencent-7zip-members.txt`.

Run `Measure-Paths.ps1 -Run <fresh-name> -Members <member-list>` for two stage-only pairs. Once the fix is in the checkout, the experiment uses that code as the candidate and restores the original setter only in the private baseline stage. `-StageOnly` builds both without running the parser; the reconstructed baseline and candidate simulator hashes were checked against their frozen counterparts. Run `Compare-Outputs.ps1 -RunDirectory <run-directory>` to regenerate the JSON comparison from the existing compressed artifacts without running parsers again.

For a corpus run or operand trace, the paths in `stock.json` and `candidate.json` must point to full exports with both NSIS and Toolkit under `Plugins`. Use the existing comparison scripts to read historical result JSON without rebuilding its stage.
