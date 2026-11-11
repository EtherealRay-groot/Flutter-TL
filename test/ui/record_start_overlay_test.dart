import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tl_app/ble/ble_transport.dart';
import 'package:tl_app/core/protocol/sensor_data.dart';
import 'package:tl_app/state/app_controller.dart';
import 'package:tl_app/state/app_state.dart';
import 'package:tl_app/ui/dialogs/logistics_dialog.dart';
import 'package:tl_app/ui/scanner_screen.dart';

import '../ble/fake_ble_transport.dart';

const _deviceId = 'AA:BB:CC:DD:EE:FF';

BleScanResult _scanResult() {
  final payload = Uint8List.fromList([
    0x05, 0x00,
    0x01, 0x2C,
    0x00, 0x00,
    0x19, 0x00,
    0x32,
    0x0B, 0xB8,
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

void main() {
  testWidgets('开始确认弹窗顺序正确，且密码弹窗显示在最上层',
      timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final transport = fullDevice();
    final container = ProviderContainer(
      overrides: [bleTransportProvider.overrideWithValue(transport)],
    );
    addTearDown(container.dispose);
    AppState appState() => container.read(appControllerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ScannerScreen()),
      ),
    );
    await tester.pump();

    final controller = container.read(appControllerProvider.notifier);
    await controller.startScan();
    transport.emitScan(_scanResult());
    await tester.pump();

    // 叠放顺序与是否已连接无关，这里直接打开记录弹窗，避免 FakeAsync
    // 下等待 DeviceConnection.connect 的 200ms 延时。
    controller.showRecordDialog(_deviceId);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('30秒'));
    await tester.pump();
    expect(appState().hasSelectedInterval, isTrue);

    await tester.ensureVisible(find.text('开始'));
    await tester.tap(find.text('开始'));
    await tester.pump();
    expect(appState().showStartConfirmDialog, isTrue);

    // 窄屏下三个按钮竖排：是 → 否 → 取消。
    final yConfirm = tester.getCenter(find.text('是，清除并重新开始')).dy;
    final yReject = tester.getCenter(find.text('否，保留数据')).dy;
    final yCancel = tester.getCenter(find.text('取消')).dy;
    expect(yConfirm, lessThan(yReject));
    expect(yReject, lessThan(yCancel));

    // 确认弹窗若被记录弹窗盖住，这里会点到记录弹窗的遮罩层。
    await tester.tap(find.text('是，清除并重新开始'), warnIfMissed: false);
    await tester.pump();
    expect(appState().showStartConfirmDialog, isFalse);
    expect(appState().showPasswordDialog, isTrue);

    // 密码弹窗必须显示在记录弹窗之上，否则这个点击会落到记录弹窗遮罩。
    await tester.tap(find.text('取消'), warnIfMissed: false);
    await tester.pump();
    expect(appState().showPasswordDialog, isFalse);

    await tester.runAsync(() => controller.stopScan());
  });

  testWidgets('记录中当前记录间隔按钮显示为红色',
      timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final transport = fullDevice();
    final container = ProviderContainer(
      overrides: [bleTransportProvider.overrideWithValue(transport)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ScannerScreen()),
      ),
    );
    await tester.pump();

    final controller = container.read(appControllerProvider.notifier);
    await controller.startScan();
    transport.emitScan(_scanResult());
    await tester.pump();

    controller.showRecordDialog(_deviceId);
    await tester.pump();
    await tester.tap(find.text('30秒'));
    await tester.pump();

    controller.startRecordingDirectly();
    await tester.pump(const Duration(milliseconds: 150));

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '30秒'),
    );
    final theme = Theme.of(tester.element(find.text('30秒')));
    expect(
      button.style?.backgroundColor?.resolve({WidgetState.disabled}),
      theme.colorScheme.error,
    );

    await tester.runAsync(() => controller.stopScan());
  });

  testWidgets('物流弹窗的跳过和取消在同一行', (tester) async {
    final container = ProviderContainer(
      overrides: [bleTransportProvider.overrideWithValue(fullDevice())],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LogisticsDialog())),
      ),
    );
    await tester.pump();

    expect(
      tester.getCenter(find.text('跳过')).dy,
      tester.getCenter(find.text('取消')).dy,
    );
  });
}
