/// 二维码内容校验（纯 Dart，便于单测，不依赖相机插件）。
library;

final RegExp _macHex = RegExp(r'^[0-9A-Fa-f]{12}$');

/// 二维码内容是否是 MAC 地址：去 `:`、`-`、空白后必须恰好 12 位十六进制。
///
/// 现场标签上的二维码通常是 `F1:11:42:8B:EE:B2`，也兼容无分隔符的写法。
bool isMacQrPayload(String text) =>
    _macHex.hasMatch(text.replaceAll(RegExp(r'[:\-\s]'), ''));
