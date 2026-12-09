# iOS 真机验证与 TestFlight 发布（Windows + GitHub Actions）

适用前提：

- 仓库 `EtherealRay-groot/Flutter-TL` 保持 **public**（2026-12-03 核对为公开仓库）。
- 已有 **付费 Apple Developer Program**（因此不再走免费 Apple ID 的 7 天侧载）。
- 开发机只有 Windows，手上没有 Mac。

> 本机完整流程手册（含账号/Key ID、故障实录、分步发布命令）放在**仓库外**：
> `D:\Flutter\ios-windows-testflight-runbook.md`。

目标：改完 Dart 代码后，在 Windows 上一条命令出 Release 包，直接进 TestFlight，
iPhone 用 TestFlight 安装并验证 BLE。

## 0. 为什么是这条路

- 编译只能在 macOS 上完成（Xcode / clang / codesign），Windows 侧只负责触发构建和收包。
- 公开仓库的标准 GitHub-hosted runner（含 macOS）不计入分钟数，构建免费；私有仓库的
  macOS 分钟按 10 倍折算（免费 2000 分钟 ≈ 200 macOS 分钟）。这也是原设计文档里
  “不使用 GitHub Actions”那条理由失效的原因。
- 有付费账号就不必再用免费 Apple ID 侧载：TestFlight 内部测试**免 Beta 审核**、
  构建 90 天有效、不用连电脑，比 7 天证书稳。
- 证书与 App Store 描述文件由 `ios-builder` 通过 App Store Connect API 自动创建，
  不需要 Mac，也不用在开发者后台手工点。

## 0.1 当前进度（2026-12-03）

| 阶段 | 状态 |
|---|---|
| 云端编译验证 | ✅ 通过。Flutter 3.47.9 + Xcode 26.6，`flutter analyze`/`flutter test` 全绿，`Runner.app` 37.2 MB，IPA 18.4 MB |
| 产物核对 | ✅ 包结构 `Payload/Runner.app` 正确；`Info.plist` 版本 1.0.0(1)、`MinimumOSVersion 15.0`、`ITSAppUsesNonExemptEncryption=false`、两条蓝牙用途文案齐全；中文字体 `NotoSansSC-VF.ttf` 已打进包（该次构建的 bundle id 是 `com.etherealray.tlapp`，2026-12-08 已统一为 `com.kunlunlink.tlth`） |
| 套装 ID 统一 | ✅ App Store Connect 的 App 记录用 `com.kunlunlink.tlth`（App 记录的套装 ID 不可改），工程 pbxproj 与 `builder.json` 已对齐 |
| ios-builder 流水线 | ✅ `.github/workflows/ios-build.yml` + `builder.json` 已接入并跑通未签名 Release 构建（run `47073035290`） |
| 签名 / TestFlight | ✅ 2026-12-08：Apple Distribution 证书 + App Store 描述文件已签发；build 2 上传后 **VALID**，已加入 TestFlight 内测组「内部测试」，测试员 `1055450648@qq.com` 已邀请 |

## 1. 一次性准备（浏览器 + Windows，只需做一次）

### 1.1 建 App 记录

1. <https://appstoreconnect.apple.com> → 我的 App → **+** → 新建 App。
2. 平台 iOS；主语言简体中文；Bundle ID 选 `com.kunlunlink.tlth`
   （列表里没有就先在「证书、标识符和描述文件 → Identifiers」注册）；
   SKU 可填 `tlapp-ios-001`。
3. App 名称在 App Store 全局唯一，`TL` 可能已被占用；被占用时先用
   `TL 温湿度记录仪` 之类的名字，上架前再调整。
4. 内部 TestFlight 不要求截图、描述、隐私政策，这些到上架前再补。

### 1.2 建 App Store Connect API Key

1. App Store Connect → 用户和访问 → 集成 → App Store Connect API → 团队密钥 → **+**。
2. 名称 `Builder`；角色选 **Admin**（选 App 经理时必须额外勾选
   “证书、标识符和描述文件”权限，否则建不了证书）。
3. 记下 **Issuer ID**、**Key ID**，下载 `AuthKey_XXXXXXXXXX.p8`（只能下载一次）。

### 1.3 Windows 上安装 builder

1. 从 <https://github.com/MobAI-App/ios-builder/releases> 下载
   `builder-windows-amd64.exe`，改名为 `builder.exe`。本机已装到
   `D:\Flutter\tools\builder.exe`（v0.11.0，SHA256 已核对）。
2. 登录 GitHub。正常情况走浏览器设备码流程：

```powershell
builder auth github
builder auth apple --issuer-id <ISSUER_ID> --key-id <KEY_ID> --key .\AuthKey_XXXXXXXXXX.p8
builder auth status
```

无浏览器/自动化场景下，`builder` 会退回去读 `%APPDATA%\ios-builder\token`
（纯文本 token）。本机已把 Git Credential Manager 的 token 写进该文件，
`builder auth status` 显示 `github: login available`，因此 **不需要再跑
`builder auth github`**。

`.p8` 只留在本机，不要提交进仓库。构建机只负责编译与签名，上传动作在 Windows 本地完成。

## 2. 流水线（已完成，无需重跑 init）

2026-12-03 已执行过 `builder init`，仓库里有：

- `.github/workflows/ios-build.yml`（1340 行，builder 生成的正式构建流水线，
  支持 `workflow_dispatch` 与 `ios-build/*` tag 触发，内置 CocoaPods 缓存、
  DerivedData 缓存、签名证书安装与 IPA 导出）
- `.github/workflows/ios-unsigned.yml`（手写的编译验证流水线，只手动触发，
  不依赖任何签名材料，用于快速确认 iOS 能否编译）
- `builder.json`：`ios.path=ios`、`scheme=Runner`、`configuration=Release`、
  `ios.bundleId=com.kunlunlink.tlth`、`profiles.store.distribution=store`、
  `flutter.version=3.47.9`

只有换机器或想刷新 workflow 时才需要重跑：

```powershell
builder init      # 覆盖生成 .github/workflows/ios-build.yml，交互式提问
```

注意：

- 别加 `--provider codemagic`：会**覆盖**现有手写的 `codemagic.yaml` 并生成
  `.builder/ci/runner.sh`。`codemagic.yaml` 保留为备选方案。
- `builder init` 生成的 `ios-share.yml`（MobAI 模拟器分享）已删除，我们没有用
  MobAI，它需要额外的 `MOBAI_API_KEY` secret。

签名配置（**待 App Store Connect API Key 到位后执行**）：

```powershell
builder signing setup --distribution store
```

它会注册 App ID、签发 Apple Distribution 证书、创建 App Store 描述文件，并把证书、
密码、描述文件写进本仓库的 Actions secrets（`IOS_CERTIFICATE_STORE`、
`IOS_CERTIFICATE_PASSWORD_STORE`、`IOS_PROVISIONING_PROFILE_STORE`、
`IOS_EXTENSION_PROFILES_STORE`）。命令会先打印计划并要求确认。

## 3. 日常出包（一条命令）

```powershell
builder ios release --profile store --group "内部测试" --notes "验证 iOS BLE"
```

链路：打工作区快照 → 推隐藏 ref 触发 Actions（macOS）→ `flutter build ios` Release
+ 签名 → 下载 IPA 到 `dist/` → 从 Windows 上传 App Store Connect → 等处理完成 →
加入 TestFlight 内部组。

- 首次约 15–25 分钟；builder 的 DerivedData/Pods 缓存命中后会快一些（本机实测无缓存
  4 分 48 秒完成编译）。
- build number 自动取 App Store Connect 上该 App 的最高值 +1，不用手改 `pubspec.yaml`。
- 只想出包不上传：`builder ios build --profile store`，产物在 `dist/*.ipa`。
- 只想独立上传已有 IPA：`builder ios upload --ipa <file> --wait`。

### 3.1 本机已知环境问题：产物下载会失败

`builder ios build` 在下载 Actions artifact 时可能报：

```
failed to download artifact: ... dial tcp: lookup productionresultssa12.blob.core.windows.net: no such host
```

这是本机 DNS 对 GitHub 产物存储域名（Azure Blob）解析不稳定，不是构建失败。两种处理：

1. 走本机代理（本机 127.0.0.1:10808 可用，git 与 curl 均已验证）：

```powershell
$env:HTTPS_PROXY='http://127.0.0.1:10808'
$env:HTTP_PROXY='http://127.0.0.1:10808'
builder ios release --profile store
```

2. 已经构建成功时不必重跑，用仓库里的脚本取包（API + curl 断点续传、自动重试）：

```powershell
.\scripts\get-ipa.ps1 -RunId <run-id>
builder ios upload --ipa dist\TL-<run-id>.ipa --wait
builder ios submit --testflight --group "内部测试" --notes "改动说明"
```

脚本是 UTF-8 BOM 编码（PowerShell 5.1 解析中文注释所需），改动时不要丢掉 BOM。

### 3.2 发布记录

| 日期 | build | 结果 |
|---|---|---|
| 2026-12-08 | 1 | 上传被 Apple 拒绝：`ITMS-90683` 缺 `NSPhotoLibraryUsageDescription`（处理阶段 FAILED） |
| 2026-12-08 | 2 | ✅ VALID；已加入 TestFlight 内测组「内部测试」 |
| 2026-12-08 | 3 | ✅ VALID；更换应用图标（提交 `3ad0bf6`，run `48033419413`，upload `f5afcfa9`），已加入「内部测试」 |
| 2026-12-09 | 4 | ✅ VALID；扫描筛选 + 二维码扫描（提交 `c23e5ed`，run `48210989386`，upload `c9adbbfa`），已加入「内部测试」 |
| 2026-12-09 | 5 | ✅ VALID；修正扫描时筛选面板被整页 loading 顶掉（提交 `11b4bd7`，run `48218656939`，upload `27bb5649`），已加入「内部测试」 |

`ITMS-90683` 的原因：`file_saver` 0.7.0 的 iOS `Gallery.swift` 引用了 `PHPhotoLibrary`
（读写与只写两种权限）。运行时我们并没有调用它（iOS 导出走系统分享面板），但 Apple
的静态检查仍要求 Info.plist 提供用途文案，因此补了
`NSPhotoLibraryUsageDescription` 与 `NSPhotoLibraryAddUsageDescription` 两条。

上传时还会看到一条 `90725` 警告（当前用 iOS 26.5 SDK 构建，2027-04 起要求 iOS 27
SDK）。现在不影响，届时升级 Flutter/Xcode 即可。

## 4. iPhone 上安装

1. App Store 安装 **TestFlight**，用同一个 Apple ID 登录。
2. App Store Connect → TestFlight → 内部测试：把自己加进「内部测试」组
   （或 `builder asc testers add you@example.com --group "内部测试"`）。
3. 构建处理完成后（10–30 分钟）TestFlight 里出现 `TL`，点安装。
4. 首次打开会弹蓝牙权限。若之前误点过拒绝：设置 → 隐私与安全性 → 蓝牙，重新打开。

## 5. 真机验证清单（iOS 首轮）

- [ ] App 能启动，不闪退。
- [ ] 首次进入出现蓝牙权限弹窗，文案为中文。
- [ ] 能扫描到 TL 温湿度记录仪（名称可能为空，需靠 service data 识别）。
- [ ] 能连接、输入密码并完成 FFC3 认证。
- [ ] 能读取历史记录并显示曲线。
- [ ] 能导出 CSV 和 PDF，中文不乱码。
- [ ] 能调起系统分享面板保存/发送文件。

上传不需要先处理图标：`Icon-App-1024x1024@1x.png` 是 1024×1024 的
RGB PNG（无 alpha 通道），不会触发 `ITMS-90717` 的透明通道报错。
图标源图与生成脚本见 `assets/icon/` 与 `scripts/generate_app_icons.py`。

## 6. iOS 上排查问题的现实办法

Windows 上没有 `flutter logs`，TestFlight 包也拿不到 stdout，所以：

- 优先用 App 内的日志与诊断界面：`ProbeScreen` 可临时作为 `main.dart` 的 `home`，
  逐个验证扫描字段、MTU、服务、记录、FFC5 物流与日志，再重新出包看屏幕。
- 需要系统日志时，在 Windows 装 `libimobiledevice` 的 `idevicesyslog`，用数据线
  连 iPhone 抓 `os_log`。
- TestFlight 的崩溃报告只在 App Store Connect 与 Xcode Organizer 里，Windows 侧
  只能看 App Store Connect 的构建状态与 TestFlight 反馈。

已知的 iOS 平台差异（代码里已处理，仍需真机确认）：

- MTU 由系统管理，`requestMtu` 只返回当前值（`lib/ble/universal_ble_transport.dart`）。
- 设备标识是 CBPeripheral UUID，不是 MAC，代码按不透明 `deviceId` 处理。
- 拿不到 Scan Response 里的名称，只能靠广播字节解析（`ScanRecordBuilder`）。
- 导出走临时文件 + 系统分享面板（`lib/export/export_service.dart`）。

## 7. 常见问题

| 现象 | 处理 |
|---|---|
| `builder ios build` 报找不到 workflow | workflow 没进 `main`（2026-12-03 已推送），先 `git pull` 确认 |
| 报 `not authenticated. Run: builder auth github` | `builder auth github`，或写 `%APPDATA%\ios-builder\token`（见 1.3） |
| 下载产物 `no such host` / 极慢 | 见 3.1，设 `HTTPS_PROXY` 或改用 `ios upload --ipa` |
| 签名报证书数量超限 | Apple 限额（Development 2 / Distribution 3），后台删掉不用的再重跑 |
| 上传报 `ITMS-90683` 缺用途文案 | 补 `NSPhotoLibraryUsageDescription` / `NSPhotoLibraryAddUsageDescription`（`file_saver` 引用相册 API），见 3.2 |
| 上传报 `ITMS-90189` build number 重复 | 用 `ios release` 自动递增，别手工重复号 |
| 上传后显示 Missing Compliance | `Info.plist` 的 `ITSAppUsesNonExemptEncryption=false` 会自动回答，无需操作 |
| TestFlight 看不到构建 | 等 10–30 分钟处理；看 App Store Connect 的构建状态与邮件 |
| 构建日志里 CocoaPods 报错 | 首次会生成 `ios/Podfile`，把生成的 `Podfile` 与 `Podfile.lock` 提交后再跑 |
| 想退回 Codemagic | 见 `docs/ios-build-guide.md`，`codemagic.yaml` 未改动 |

## 8. 费用与限制

- GitHub Actions：公开仓库的标准 runner 免费；若以后转私有，macOS 分钟按 10 倍计。
- 公开仓库的 secrets 不对匿名访问者开放，来自 fork 的 PR 也拿不到 secrets；但源码本身
  是公开的，这一点需要接受。
- TestFlight 内部测试最多 100 台设备，单个构建 90 天过期。
- Flutter 版本在 `builder.json` 的 `flutter.version`（当前锁 3.47.9）；实测 Actions 能拉到。
- 免费 Apple ID 侧载（Sideloadly、7 天证书）不再是主线，仅作为没有付费账号时的兜底，
  步骤仍保留在 `docs/ios-build-guide.md`。
