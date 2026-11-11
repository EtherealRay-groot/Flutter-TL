import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:test/test.dart';
import 'package:tl_app/ble/ble_transport.dart';
import 'package:tl_app/core/protocol/ibeacon_codec.dart';
import 'package:tl_app/core/protocol/sensor_data.dart';
import 'package:tl_app/state/app_controller.dart';
import 'package:tl_app/state/app_state.dart';

import '../ble/fake_ble_transport.dart';

const _deviceId = 'AA:BB:CC:DD:EE:FF';

BleScanResult _scanResult(int intervalCode, int txPower) {
  final payload = Uint8List.fromList([
    intervalCode,
    txPower,
    0x01, 0x2C, // 记录间隔 300s
    0x00, 0x02, // 记录条数
    0x19, 0x00, // 25.00 ℃
    0x32, // 湿度
    0x0B, 0xB8, // 电池 3000 mV
  ]);
  return BleScanResult(
    deviceId: _deviceId,
    name: 'TL8BEEB2',
    rssi: -50,
    manufacturerData: {0x4B4C: payload},
    serviceData: const {},
    services: const [],
    rawScanRecord: ScanRecordBuilder.build(
      manufacturerData: {0x4B4C: payload},
      name: 'TL8BEEB2',
    ),
  );
}

Future<void> _waitFor(bool Function() condition, String what) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('等待超时: $what');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('写入广播间隔/发射功率成功后，重开参数弹窗回填写入值', () async {
    final transport = fullDevice();
    final container = ProviderContainer(
      overrides: [bleTransportProvider.overrideWithValue(transport)],
    );
    addTearDown(container.dispose);
    final controller = container.read(appControllerProvider.notifier);
    AppState appState() => container.read(appControllerProvider);

    // 扫描到设备：广播里是固件默认值（500ms / 0 dBm）
    await controller.startScan();
    transport.emitScan(_scanResult(5, 0));
    await Future<void>.delayed(Duration.zero);

    await controller.connect(_deviceId);
    transport.emit(BleUuids.ffc0, BleUuids.ffc4, '24@C3'.codeUnits);

    controller.showParamEditor(_deviceId);
    expect(appState().currentIntervalCode, 5);
    expect(appState().currentTxPower, 0);

    final s = appState();
    await controller.writeAllParams(
      intervalCode: 10,
      txPower: 9,
      nameInput: s.beaconName,
      uuidInput: IBeaconCodec.formatUuidHex(s.beaconUuidHex),
      majorInput: '${s.beaconMajor}',
      minorInput: '${s.beaconMinor}',
      companyInput: IBeaconCodec.companyToHex(s.beaconCompany),
      rssiInput: '${s.beaconRssi1m}',
    );

    await _waitFor(
      () => transport.writeLog.any((e) => e.endsWith(':240a')),
      '写入 A6 广播间隔',
    );
    transport.emit(BleUuids.ffc0, BleUuids.ffc4, '24@0A6'.codeUnits);

    await _waitFor(
      () => transport.writeLog.any((e) => e.endsWith(':2409')),
      '写入 A7 发射功率',
    );
    transport.emit(BleUuids.ffc0, BleUuids.ffc4, '24@0A7'.codeUnits);

    await _waitFor(() => !appState().paramBusy, '参数写入完成');
    expect(appState().editResult, '✅ 全部写入成功');

    // 关掉弹窗再打开（模拟断开重连后再次进入参数界面）
    controller.dismissParamDialog();
    controller.showParamEditor(_deviceId);

    expect(appState().currentIntervalCode, 10);
    expect(appState().currentTxPower, 9);
  });
}
