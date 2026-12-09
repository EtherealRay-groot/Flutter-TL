# 扫描筛选与二维码扫描设计

日期：2026-12-09
状态：已确认（用户选定：MAC+Major+Minor+RSSI、不持久化、卡片优先显示 MAC、扫码后填入筛选框）

## 1. 背景与目标

现场可能同时有几十台 TL 温湿度记录仪在广播，列表按 RSSI 排序后仍然难找。
参考工程 `D:\Flutter\tag_app` 已实现「筛选面板 + 二维码扫描」，本设计把这套能力移植到
tl_app，并修正一处与 iOS 相关的关键差异：**按 MAC 过滤必须用广播里解析出来的 MAC**，
因为 iOS 的 `deviceId` 是 `CBPeripheral` UUID，不是 MAC。

目标：

1. 设备卡地址行显示广播解析出的 MAC（解析不到时回退 `deviceId`）。
2. 列表支持按 MAC / Major / Minor / RSSI 筛选。
3. AppBar 提供扫码入口，扫到 MAC 二维码后填入 MAC 筛选并关闭扫码页。

非目标：过滤条件持久化（与现有温度单位、报警阈值一样只存内存）、按 UUID 过滤、
扫码后自动重连/自动扫描。

## 2. 协议依据

`TL _Protrcol v1.0.md` 第二节：扫描响应的 Service Data 段（AD Type `0x16`，
Service UUID `0x4C4B` 小端）字段布局：

| 偏移 | 长度 | 字段 |
|---|---|---|
| 0-1 | 2 | Service UUID `4C 4B` |
| 2-3 | 2 | 电池电压 (mV, BE) |
| 4 | 1 | 广播间隔编码 |
| 5 | 1 | 发射功率 (int8) |
| 6-11 | 6 | **MAC 地址（显示序）** |
| 12-13 | 2 | 记录条数 (BE) |
| 14-16 | 3 | 温度整数/小数/湿度 |

v2.0 的 `0xFF` 制造商数据段没有 MAC 字段（`sensor_data.dart` 的 v2.0 分支也没有），
因此 `parseMacAddress` 只查 `0x16` 段，返回 `null` 时由 UI 回退到 `deviceId`。

iBeacon 的 Major/Minor 来自 `0xFF` iBeacon 段的 `value[20..23]`，已由
`IBeaconCodec.parseConfig` 解析，本次直接复用，不新增解析代码。

## 3. 数据模型

### 3.1 协议层（纯 Dart）

`lib/core/protocol/sensor_data.dart` 新增：

```dart
/// 从 AD 0x16（Service UUID 4C4B）的 [6..11] 取 MAC，格式 F1:11:42:8B:EE:B2。
/// 没有该段或长度不足返回 null。
static String? parseMacAddress(Uint8List? scanRecordBytes)
```

### 3.2 筛选模型（纯 Dart）

新增 `lib/core/scan/scan_filter.dart`：

```dart
class ScanFilter {
  const ScanFilter({this.mac = '', this.major = '', this.minor = '', this.rssi = 60});
  final String mac;    // 原始输入
  final String major;  // 原始输入，parse 失败视为未启用
  final String minor;
  final int rssi;      // 0..60，对应阈值 -(rssi + 40) dBm

  int get rssiThreshold => -(rssi + 40);
  bool get isActive => ...;   // 任一条目生效

  bool matches({String? mac, required String deviceId, IBeaconConfig? beacon});
  ScanFilter copyWith({String? mac, String? major, String? minor, int? rssi});
}

/// 去 `:`、`-`、空格并转大写。扫码得到全地址，手输常见部分地址。
String normalizeMac(String raw);
```

匹配规则：

- MAC：`normalizeMac(query)` 非空时，要求 `normalizeMac(mac ?? deviceId)` **包含** query。
  用包含而不是全等，手输半截也能逐步收缩；扫码填的是完整 MAC，等价于全等。
- Major/Minor：`int.tryParse` 成功时要求 `beacon?.major == 值`。设备没有 iBeacon 段时
  （`beacon == null`）视为不匹配。
- RSSI：`rssi >= threshold`。

> `ScanFilter.matches` 里也带 RSSI 参数，只是为了单测方便；生产路径上 RSSI 在
> 扫描回调处过滤（见 4.1），两者共用 `rssiThreshold`。

## 4. 过滤位置

### 4.1 RSSI：扫描入列时过滤

在 `AppController._onScanResult` 里，TL/名称判定通过后：

```dart
if (result.rssi < state.filter.rssiThreshold) {
  // 低于阈值：尚未连接的设备从列表移除；已连接/连接中保留
  ...
  return;
}
```

已连接或连接中的设备永远保留（信号抖动不该让正在操作的设备消失）。
滑杆变化时立刻按新阈值重剪一次现有列表（`setRssiFilter` → `_pruneByRssi()`）。

### 4.2 MAC / Major / Minor：渲染时过滤

这三项不改变 `state.devices`，只在 `ScannerScreen` 渲染列表时用
`ScanFilter.matches` 过一遍，改输入即时生效；清空条件后原设备立刻回来。
已连接的设备同样受这三项过滤（用户明确要找某台设备时，列表应只剩它）。

## 5. UI

1. `lib/ui/widgets/filter_panel.dart`：可折叠面板。
   - 标题行：放大镜图标 + 「筛选」+ 右侧「N 个设备」+ 展开箭头。
   - 展开后：MAC / Major / Minor 三个 `TextField`（带清除按钮）+ 自绘 RSSI 滑杆
     （0..60 → -40..-100 dBm，拖动结束才写回，避免每帧重建整张列表）。
   - 样式沿用 tag_app：`surfaceContainerHighest` α0.4 背景、圆角 4。
2. `lib/ui/qr_scanner_screen.dart`：全屏扫码页，`mobile_scanner` 相机预览铺满、
   240dp 取景框、金色四角、2 秒循环扫描线、关闭与闪光灯按钮、错误条 2 秒消失。
   识别结果去空白后必须是 12 位 hex（允许 `:`/`-` 分隔），否则提示
   「二维码内容不是有效的 MAC 地址」并继续扫描。
3. `ScannerScreen`：
   - AppBar `actions` 增加扫码按钮（`Icons.qr_code_scanner`），扫描中与刷新按钮并列。
   - `body` 列表顶部插入 `FilterPanel`。
   - 空列表文案区分「没扫到设备」与「筛选无匹配」。
   - Stack 末尾追加 `state.showQrScanner` 的全屏层（在弹窗之上，避免被遮住）。
4. `DeviceCard`：地址行 `device.mac ?? device.deviceId`。

## 6. 权限与依赖

- `pubspec.yaml`：`mobile_scanner: ^7.5.0`。
- Android `AndroidManifest.xml`：
  `<uses-permission android:name="android.permission.CAMERA" />` 与
  `<uses-feature android:name="android.hardware.camera" android:required="false" />`
  （无摄像头的设备仍可安装，只是扫码页不可用）。
- iOS `Info.plist`：`NSCameraUsageDescription`（中文：需要摄像头权限来扫描二维码中的 MAC 地址）。
- 不改动现有的蓝牙权限，尤其是 `BLUETOOTH_SCAN` 的 `neverForLocation`。

## 7. 测试

- `test/core/protocol/sensor_data_test.dart`：
  - 用协议文档 6.2 的完整扫描响应示例解析出 `F1:11:42:8B:EE:B2`；
  - 只有 `0xFF` v2.0 段时返回 `null`；AD 长度错位时不越界。
- `test/core/scan/scan_filter_test.dart`：
  - `normalizeMac` 处理大小写与分隔符；`matches` 的包含匹配；
  - Major/Minor 全等、无 iBeacon 段时不匹配；
  - 阈值边界（等于阈值算通过）；`isActive`。
- 现有 `flutter test` 全绿、`flutter analyze` 无新增问题、`flutter build apk --debug` 通过。

## 8. 风险

- `mobile_scanner` 引入原生相机依赖，iOS 侧新增 Pod，TestFlight 需重新出包；
  Android 侧首次构建会下载相机相关依赖。
- iOS 真机相机权限弹窗、Android 13+ 相机权限均无法在 Windows 上验证，需真机确认。
- 若某批固件只广播 v2.0 段（无 MAC），MAC 过滤会回退到 `deviceId`，在 iOS 上即 UUID；
  这属于协议限制，不是实现缺陷，设备卡会如实显示 UUID。
