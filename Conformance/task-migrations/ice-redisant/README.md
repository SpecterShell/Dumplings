# Redisant bilingual release notes

`Packages.json` pins the 19 Ice package versions and Windows archives confirmed by read-only GitHub release queries on 2026-12-04. Each version had exactly one matching row followed by an `update-ul` on both vendor sites. The Ice handler checks the product logo route and localized download link. Some English pages declare `zh-CN` on the HTML root, and the Chinese Pulsar Assistant page uses an English history heading, so neither is reliable for choosing a locale. Release dates still come from GitHub.

The frozen replay runs each real task against a synthetic ZIP and two synthetic history pages. It checks the installer URL, hash, nested executable, release date and exact localized notes. Negative fixtures leave only the affected locale pending, and a dry retry fetches only that locale for the saved version. A separate NoSQL Assistant fixture uses the archived `1.1.5.2` release to check that dry mode leaves state untouched even with writes enabled, while a non-dry run saves a snapshot without Ice. Run Pester with `TestResult.Enabled = $false`.

## Excluded

- [ZooKeeper Assistant](https://github.com/chenjing1294/zookeeper-assistant-release/releases/tag/v2.0.0.5) selects `ZA-2.0.0.6-windows.zip`. Neither the [English](https://www.redisant.com/za/download) nor [Chinese](https://www.redisant.cn/za/download) changelog has `2.0.0.6`. Both list `2.0.0.5`.
- [NoSQL Assistant](https://github.com/chenjing1294/nosql-assistant-release/releases/tag/v1.0.0.0) currently returns `v1.0.0.0` from GitHub's latest endpoint, with `MemcachedAssistant-1.0.0.1-windows.zip` as its Windows asset. Both NoSQL changelogs have a historical `1.0.0.0` row, but it cannot validate a Memcached installer. The saved NoSQL version is `1.1.5.2`.
- TinyGUI and LittleTips already use GitHub release bodies and do not use the bilingual vendor changelogs.
