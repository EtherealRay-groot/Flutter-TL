import '../protocol/ibeacon_codec.dart';

/// 扫描列表的筛选条件（纯 Dart，无 Flutter 依赖，可直接单测）。
///
/// 三个文本框都保持「原始输入」：MAC 允许手输半截做包含匹配，Major/Minor
/// 解析不出整数就当作未启用。RSSI 用 0..60 的滑杆值表示，映射到
/// -40..-100 dBm 的阈值（[rssiThreshold]）。
class ScanFilter {
  const ScanFilter({
    this.mac = '',
    this.major = '',
    this.minor = '',
    this.rssi = rssiDefault,
  });

  /// 滑杆满格：阈值 -100 dBm，相当于不过滤。
  static const int rssiDefault = 60;
  static const int rssiSliderMax = 60;

  final String mac;
  final String major;
  final String minor;

  /// 滑杆值 0..60。
  final int rssi;

  /// 实际阈值 (dBm)：0 → -40，60 → -100。
  int get rssiThreshold => -(rssi + 40);

  /// 是否有任何条件生效（决定列表空态文案与面板角标）。
  bool get isActive =>
      normalizeMac(mac).isNotEmpty ||
      int.tryParse(major.trim()) != null ||
      int.tryParse(minor.trim()) != null ||
      rssi < rssiDefault;

  /// RSSI 是否达到阈值（等于阈值算通过）。
  ///
  /// **非负值一律视为无效**：iOS 的 CoreBluetooth 约定 RSSI=127 表示
  /// 「该值不可用」（Apple 文档："A value of 127 is reserved and indicates
  /// the RSSI was not available."），而 universal_ble 原样透传；
  /// Android 偶尔也会给 0。真实 2.4G 信号不可能为正 dBm，
  /// 若不拦，127 会绕过所有阈值进入列表，显示成「127 dBm」的假设备。
  bool rssiPasses(int value) => value < 0 && value >= rssiThreshold;

  /// 设备是否通过 MAC / Major / Minor / RSSI 全部条件。
  ///
  /// [mac] 是广播里解析出的 MAC；为空时退回用平台 [deviceId]（Android 是 MAC，
  /// iOS 是 CBPeripheral UUID）。[rssi] 只在需要一并判定时传入。
  bool matches({
    required String? mac,
    required String deviceId,
    IBeaconConfig? beacon,
    int? rssi,
  }) {
    final query = normalizeMac(this.mac);
    if (query.isNotEmpty && !normalizeMac(mac ?? deviceId).contains(query)) {
      return false;
    }

    final majorValue = int.tryParse(major.trim());
    if (majorValue != null && beacon?.major != majorValue) return false;

    final minorValue = int.tryParse(minor.trim());
    if (minorValue != null && beacon?.minor != minorValue) return false;

    if (rssi != null && !rssiPasses(rssi)) return false;

    return true;
  }

  ScanFilter copyWith({String? mac, String? major, String? minor, int? rssi}) {
    return ScanFilter(
      mac: mac ?? this.mac,
      major: major ?? this.major,
      minor: minor ?? this.minor,
      rssi: (rssi ?? this.rssi).clamp(0, rssiSliderMax),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ScanFilter &&
      other.mac == mac &&
      other.major == major &&
      other.minor == minor &&
      other.rssi == rssi;

  @override
  int get hashCode => Object.hash(mac, major, minor, rssi);
}

/// 去掉 `:`、`-`、空白并转大写，用于 MAC 比较。
String normalizeMac(String raw) =>
    raw.replaceAll(RegExp(r'[:\-\s]'), '').toUpperCase();
