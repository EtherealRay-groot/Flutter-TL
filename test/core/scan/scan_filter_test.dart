import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tl_app/core/protocol/ibeacon_codec.dart';
import 'package:tl_app/core/scan/scan_filter.dart';

void main() {
  test('ScanFilter is inactive by default and threshold is -100 dBm', () {
    const f = ScanFilter();
    expect(f.isActive, isFalse);
    expect(f.rssiThreshold, -100);
    expect(
      f.matches(mac: 'F1:11:42:8B:EE:B2', deviceId: 'AA:BB:CC:DD:EE:FF', beacon: null),
      isTrue,
    );
  });

  test('normalizeMac strips separators and upper-cases', () {
    expect(normalizeMac('f1:11:42:8b:ee:b2'), 'F111428BEEB2');
    expect(normalizeMac('f1-11-42-8b-ee-b2'), 'F111428BEEB2');
    expect(normalizeMac('  F1 11 42 8B EE B2 '), 'F111428BEEB2');
    expect(normalizeMac(''), '');
  });

  test('MAC filter matches a substring of the advertised MAC', () {
    final f = const ScanFilter().copyWith(mac: '8b:ee');
    expect(
      f.matches(mac: 'F1:11:42:8B:EE:B2', deviceId: 'uuid', beacon: null),
      isTrue,
    );
    expect(
      f.matches(mac: 'F1:11:42:00:00:00', deviceId: 'uuid', beacon: null),
      isFalse,
    );
  });

  test('MAC filter falls back to deviceId when the advertisement has no MAC', () {
    final f = const ScanFilter().copyWith(mac: 'AABBCC');
    expect(
      f.matches(mac: null, deviceId: 'AA:BB:CC:DD:EE:FF', beacon: null),
      isTrue,
    );
    expect(
      f.matches(mac: null, deviceId: '1E2D3C4B-0000-1111-2222-333344445555', beacon: null),
      isFalse,
    );
  });

  test('major/minor filters require an exact iBeacon match', () {
    final beacon = IBeaconCodec.parseConfig(_ibeaconRecord(0x1A2B, 0x3C4D));
    expect(beacon, isNotNull);

    expect(const ScanFilter().copyWith(major: '6699').matches(
          mac: 'F0:C8:1A:2B:3C:4D',
          deviceId: 'x',
          beacon: beacon,
        ), isTrue);
    expect(const ScanFilter().copyWith(major: '1').matches(
          mac: 'F0:C8:1A:2B:3C:4D',
          deviceId: 'x',
          beacon: beacon,
        ), isFalse);
    expect(const ScanFilter().copyWith(minor: '15437').matches(
          mac: 'F0:C8:1A:2B:3C:4D',
          deviceId: 'x',
          beacon: beacon,
        ), isTrue);
    expect(const ScanFilter().copyWith(minor: '2').matches(
          mac: 'F0:C8:1A:2B:3C:4D',
          deviceId: 'x',
          beacon: beacon,
        ), isFalse);
    // 没有 iBeacon 段时，Major/Minor 条件一律不匹配。
    expect(const ScanFilter().copyWith(major: '6699').matches(
          mac: 'F0:C8:1A:2B:3C:4D',
          deviceId: 'x',
          beacon: null,
        ), isFalse);
  });

  test('non numeric major/minor input is treated as inactive', () {
    expect(const ScanFilter(major: 'abc', minor: '').isActive, isFalse);
    expect(const ScanFilter(major: '0').isActive, isTrue);
  });

  test('RSSI threshold passes on the boundary and fails below it', () {
    const f = ScanFilter(rssi: 40); // -80 dBm
    expect(f.rssiThreshold, -80);
    expect(f.rssiPasses(-80), isTrue);
    expect(f.rssiPasses(-81), isFalse);
    expect(f.rssiPasses(-40), isTrue);
  });
}

/// 仅含 iBeacon 段的最小广播包，Major/Minor 走 value[20..23]。
Uint8List _ibeaconRecord(int major, int minor) {
  final bytes = <int>[
    0x02, 0x01, 0x06,
    0x1A, 0xFF, 0x4C, 0x00, 0x02, 0x15,
  ];
  bytes.addAll(List<int>.filled(16, 0xAA)); // UUID
  bytes.addAll([(major >> 8) & 0xFF, major & 0xFF]);
  bytes.addAll([(minor >> 8) & 0xFF, minor & 0xFF]);
  bytes.add(0xC3); // RSSI@1m = -61
  return Uint8List.fromList(bytes);
}
