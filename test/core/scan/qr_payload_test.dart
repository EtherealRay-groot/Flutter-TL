import 'package:test/test.dart';
import 'package:tl_app/core/scan/qr_payload.dart';

void main() {
  test('accepts a MAC with colons, dashes or no separators', () {
    expect(isMacQrPayload('F1:11:42:8B:EE:B2'), isTrue);
    expect(isMacQrPayload('f1-11-42-8b-ee-b2'), isTrue);
    expect(isMacQrPayload('F111428BEEB2'), isTrue);
    expect(isMacQrPayload('  f1:11:42:8b:ee:b2 '), isTrue);
  });

  test('rejects payloads that are not a full MAC', () {
    expect(isMacQrPayload(''), isFalse);
    expect(isMacQrPayload('https://example.com'), isFalse);
    expect(isMacQrPayload('F1:11:42:8B:EE'), isFalse);
    expect(isMacQrPayload('F1:11:42:8B:EE:B2:00'), isFalse);
    expect(isMacQrPayload('GG:11:42:8B:EE:B2'), isFalse);
    expect(isMacQrPayload('F1:11:42:8B:EE:B2\n'), isTrue);
  });
}
