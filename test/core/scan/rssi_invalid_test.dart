// iOS CoreBluetooth 约定：RSSI = 127 表示「该值不可用」
// （Apple 文档："A value of 127 is reserved and indicates the RSSI was not
// available."）。universal_ble 原样透传，因此 TL 列表里也会冒出
// 「127 dBm」的假设备，且 127 是正数、能绕过任何 RSSI 阈值。
import 'package:flutter_test/flutter_test.dart';
import 'package:tl_app/core/scan/scan_filter.dart';

void main() {
  group('RSSI 127 不能通过筛选', () {
    test('默认阈值下 127 被拒绝', () {
      const f = ScanFilter();
      expect(f.rssiPasses(127), isFalse);
    });

    test('阈值放到最松也拒绝', () {
      // rssi=0 -> 阈值 -40，是最松的一档
      const f = ScanFilter(rssi: 0);
      expect(f.rssiPasses(127), isFalse);
    });

    test('0 与其它非正值同样拒绝（真实 2.4G 信号不可能非负）', () {
      const f = ScanFilter();
      expect(f.rssiPasses(0), isFalse);
      expect(f.rssiPasses(20), isFalse);
    });

    test('正常负值不受影响', () {
      const f = ScanFilter(rssi: 30); // 阈值 -70
      expect(f.rssiPasses(-38), isTrue);
      expect(f.rssiPasses(-69), isTrue);
      expect(f.rssiPasses(-71), isFalse);
    });
  });
}
