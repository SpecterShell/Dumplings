# qoderclicn 批处理调用

把一批 winget 新包候选交给 qoderclicn 生成清单和 Dumplings 任务。

## 调用方式

```powershell
$prompt = Get-Content 'Sandbox\qoder-batch<N>-prompt.txt' -Raw
$logFile = "Sandbox\qoder-batch<N>.log"
$outFile = "Sandbox\qoder-batch<N>-out.txt"

Start-Transcript -Path $logFile -Force | Out-Null
try {
  & qoderclicn -m Qwen3.8-Flash --permission-mode bypass_permissions -w 'C:\Users\SpecterShell\Repository\Dumplings' -p $prompt *>&1 | Tee-Object -FilePath $outFile
  "EXIT=$LASTEXITCODE"
} finally { Stop-Transcript | Out-Null }
```

- `-m Qwen3.8-Flash`：模型固定，不切换。
- `--permission-mode bypass_permissions`：允许 qoder 直接写文件。
- `-w`：工作目录，固定为 Dumplings 根目录。
- `-p`：完整 prompt 文本。
- 输出同时写 transcript 和 `-out.txt` 方便回查。

## Prompt 结构

```
You are going to create new WinGet packages manifests to the winget-pkgs repo, and write corresponding Dumplings tasks for them.

Handle the following targets one at a time, in this order, each as its own separate package. Finish and validate one completely before starting the next.

1. <repo URL> (<installer type>, <version>, <description>, <stars> stars, <license>)
2. ...

Rules that apply to every one of them:
- <规则 1>
- <规则 2>
...
```

### 每个候选的必填信息

- 仓库 URL
- 安装器类型（Tauri NSIS / electron-builder / MSI / portable CLI zip 等）
- 最新版本号
- 一句产品描述
- GitHub stars
- 许可证（SPDX ID 或 NOASSERTION）
- 已知特殊情况（如 tag 与资产版本不一致、只有 portable 等）

### 通用规则清单（按包裁剪）

- 指定 winget worktree 路径和稀疏检出目录
- 安装器文件在 ~/Repository/Installer，但哈希和 URL 要重新确认
- portable GUI 跳过并说明原因
- 至少 en-US + zh-CN 两个 locale
- VM 信息：Windows 11，用户名 PandaTopo，无密码
- 先跑 Set-FiddlerProxy.ps1（VM 内）
- 不建 State.yaml / Log_*.yaml
- 验证命令：`.\Core\Index.ps1 -Name <name> -Force -Dry -ThrottleLimit 1 -EnableWrite $false -EnableMessage $false -EnableSubmit $false`
- 不加保守代码（多余 try/catch）
- VM 桌面操作用 kimi-cu-guest MCP
- 不写 InstallationNotes
- LicenseUrl/CopyrightUrl 指向 blob/HEAD
- 多 Agent 软件 Tags 参照 Multica.Multica*；自带 agent loop 的英文 Tags 加 harness
- AppsAndFeaturesEntries 只带 Publisher 时上移到 defaultLocale Publisher，原值进 Author
- Select-DumplingsAsset 单行不换行，紧邻 Installer +=；不套 for/foreach；不写 Scope（除非双 scope）
- 不写 ProductCode/InstallationMetadata/InstallerSha256/Protocols 等可解析或可继承字段
- 下载操作放进 `if ($Update.NeedsMetadata)`，用 `$Update.CandidateState.Installer[N]['NestedInstallerFiles']` 回填
- `# ReleaseNotes (locale)` 注释紧贴 Locale += 段正上方；不写处理后空检测
- 不排除标题节点；不排除 Full Changelog compare 段
- 不写 10000 字符检测和按行截断
- Config.yaml 默认删 TagPattern 和 AssetPattern
- MSI/WiX 的 UpgradeCode 写进该 installer 条目自己的 AppsAndFeaturesEntries
- PackageName/Publisher/DisplayName 只认 ARP，不翻译不杜撰
- 检查 ARP 的 SystemComponent/WindowsInstaller 实际值
- 默认语言设为软件/ARP/网站语言
- zh-CN 里与 en-US 重复的 License 删掉
- 分支名 `<package>-Newpackage`，commit message `New package: <Id> version <Version>`

## 批前检查

1. 每个候选跑完查重（本地 manifests + gh search prs open/closed + 发布商名）
2. GitHub 候选 stars ≥ 5（Package Request 豁免）
3. 确认安装器类型和版本号
4. 确认许可证
5. 建好 winget worktree（稀疏检出）

## 批后检查

1. 读 `Sandbox\qoder-batch<N>-out.txt` 尾部确认 EXIT=0
2. 检查每个 worktree 的 git status 确认清单和任务文件已生成
3. 逐个 dry 跑验证：`.\Core\Index.ps1 -Name <id> -Force -Dry -ThrottleLimit 1 -EnableWrite $false -EnableMessage $false -EnableSubmit $false`
4. 复核清单内容（ARP 字段、License、Tags、zh-CN locale）
5. 提交并推送
