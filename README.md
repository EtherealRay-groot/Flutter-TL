# TL 温湿度记录仪 — Flutter 版

用 Flutter 重写 `D:\AndroidStudioProjects\TL`（Kotlin + Jetpack Compose）。
目标双端（Android / iOS），当前阶段先在 Android 真机上验证 BLE。

## 环境

本机已配置：

- Flutter 3.47.9 / Dart 3.13.7：`D:\Flutter\flutter\bin\flutter`
- JDK 21（Temurin）：`D:\Flutter\jdk-21.0.13+9`
- Android SDK：`D:\Android_SDK`
- pub 镜像：`https://pub.flutter-io.cn`
- Flutter 引擎镜像：`https://storage.flutter-io.cn`
- Gradle 发行版镜像：已把 `android/gradle/wrapper/gradle-wrapper.properties`
  指向腾讯云镜像（services.gradle.org 在本机不可达）。

每次开新终端建议先导出：

```bash
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export ANDROID_HOME="D:\Android_SDK"
```

## 常用命令

```bash
/d/Flutter/flutter/bin/flutter pub get
/d/Flutter/flutter/bin/flutter analyze
/d/Flutter/flutter/bin/flutter test
/d/Flutter/flutter/bin/flutter build apk --debug
/d/Flutter/flutter/bin/flutter run -d <device-id>
```

## 目录

```
lib/core/protocol/   # 纯 Dart：UUID、iBeacon、广播解析、记录、FFD0 命令、FFC5
lib/core/chart/      # 纯 Dart：图表轴范围/LTTB/刻度/布局
lib/ble/             # BleTransport 抽象、universal_ble 适配、单设备连接
lib/state/           # Riverpod 控制器
lib/ui/              # 界面
test/                # 单元测试
docs/superpowers/specs/  # 设计文档
```

## 应用图标

图标源图是 `assets/icon/app_icon_source.jpg`（只做生成素材，不经 pubspec 打进包）。
改图后重跑下面这条命令，不要手工缩图——四角必须由脚本补底色，否则启动器裁剪时会露白边：

```bash
python scripts/generate_app_icons.py
```

脚本输出：

- Android 传统图标（API < 26）：`mipmap-*/ic_launcher.png`（圆角方块、四角透明）
- Android 自适应图标（API 26+）：`mipmap-*/ic_launcher_foreground.png`
  + `mipmap-anydpi-v26/ic_launcher.xml` + `values/ic_launcher_background.xml`
- iOS：`ios/Runner/Assets.xcassets/AppIcon.appiconset/` 全部尺寸（无 alpha 通道）
- 应用商店：`assets/icon/app_icon_512.png`

## 当前阶段

1. ✅ Flutter 工程、目录、依赖、Android/iOS 权限配置
2. ✅ 纯逻辑：iBeacon / 广播解析 / FFC5 / FFD0 命令
3. ✅ BLE 连接层 + 假传输层测试
4. ✅ 真机验证（Android，2026-11-03）：
   - 扫描/过滤、广播温度湿度电压/条数/iBeacon 解析
   - 连接、MTU 247、服务发现
   - FFC3 密码 `1234` 认证
   - FFD0 `0x01` 设备信息、`0x02` 开始记录、`0x03` 停止
   - FFD3 记录状态、FFD4 记录间隔
   - FFC5 508B 长读（空块正确解码）
   - FFD2 通知 + `0x08` 流式读取 16/16 条记录（时间戳/温度/湿度正确）
5. ✅ 图表核心移植（124 个测试）
6. ✅ 完整 1:1 UI：主界面、设备卡、侧边栏设置、密码/参数/记录/物流/开始确认弹窗；
   Android 12+ 动态取色与原 Compose 一致
7. ✅ CSV 导出：内容生成 + Android `MediaStore` 下载目录
8. ✅ PDF：图表渲染器 + 报告排版（中文字体、分页、图表原子块）
9. ✅ 真机端到端（2026-11-04）：
   - FFC3 认证 → FFD0 `0x08` 流式读取 **19560/19560 条**
   - CSV 659 KB、19578 行；PDF 748 KB、530 页，中文/图表/统计正常
   - 导出内容已确认；`file_saver.saveFile` 会写私有目录，已改用 `saveToDownloads`
10. ⏳ iOS 真机验证（云端编译已通过：2026-12-03 GitHub Actions 产出未签名
    Release IPA 18.4 MB，包结构与 Info.plist 已核对）
11. ✅ iOS 签名与 TestFlight（2026-12-08：build 2 上传后 VALID，已加入 TestFlight
    内测组「内部测试」；真机安装与 BLE 验证待进行）
12. ✅ 扫描筛选与二维码扫描（2026-12-09）：MAC / Major / Minor / RSSI 四条件；
    MAC 从广播 Service Data（AD 0x16）字节 6-11 解析；AppBar 扫码填入 MAC 筛选。
    单测覆盖解析与过滤规则，Android debug APK 构建通过，相机与真机筛选待验证。

### 真机验证中发现并已处理

- **所有 FFD0 控制命令（0x02/0x05/0x08 等）必须先做 FFC3 密码认证**，
  否则命令直接失败。完整 App 的连接流程必须保留密码弹窗。
- Android 上**边扫描边连接**容易卡在 connecting；连接前先 `stopScan`。
- `universal_ble` 的 `ManufacturerData.companyId` 对 TL 传感器段是 `0x4B4C`
  （广播字节 `4C 4B` 的小端解析），iBeacon 段是 `0x004C`；解析器已按字节还原。
- 设备 MAC 从广播 Service Data（AD 0x16，UUID `4C4B`）字节 6-11 解析（显示序），
  用于展示与筛选；`deviceId` 仍是连接用的不透明标识（Android 是 MAC，iOS 是
  CBPeripheral UUID）。iOS 上能否拿到该 Service Data 待真机验证。

## 协议文档

协议权威来源仍在原工程的根目录（`D:\AndroidStudioProjects\TL\*.md`），
迁移期间不要复制表格，避免分叉。
