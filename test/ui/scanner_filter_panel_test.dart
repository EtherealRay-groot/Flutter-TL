import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tl_app/state/app_controller.dart';
import 'package:tl_app/state/app_state.dart';
import 'package:tl_app/ui/scanner_screen.dart';
import 'package:tl_app/ui/widgets/filter_panel.dart';

import '../ble/fake_ble_transport.dart';

void main() {
  testWidgets('扫描中且还没有设备时，筛选面板仍然显示（不能被转圈页顶掉）',
      timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final transport = FakeBleTransport();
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
    await tester.pump();

    // 前提：正在扫描，且一台设备都还没扫到。
    expect(appState().isScanning, isTrue);
    expect(appState().devices, isEmpty);

    // 筛选面板必须还在，并且默认展开（三个输入框可见）。
    expect(find.byType(FilterPanel), findsOneWidget);
    expect(find.text('筛选'), findsOneWidget);
    expect(find.text('筛选 MAC 地址'), findsOneWidget);
    expect(find.text('筛选 Major'), findsOneWidget);
    expect(find.text('筛选 Minor'), findsOneWidget);

    // 转圈只占列表区域。
    expect(find.text('Scanning for BLE devices...'), findsOneWidget);

    // stopScan 内部 await 的是平台侧 Future，必须在 runAsync 里跑，
    // 否则 fake async 下永远等不到完成（见 record_start_overlay_test）。
    await tester.runAsync(() => controller.stopScan());
  });
}
