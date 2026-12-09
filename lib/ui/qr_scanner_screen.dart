import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/scan/qr_payload.dart';
import '../state/app_controller.dart';

/// 全屏二维码扫描层。
///
/// 相片预览铺满、240dp 方形取景框、金色四角、2 秒一循环的扫描线、关闭与闪光灯按钮。
/// 只接受内容为 MAC 地址的二维码（允许 `:` / `-` 分隔），扫到后回填 MAC 筛选并关闭本页。
class QrScannerScreen extends ConsumerStatefulWidget {
  const QrScannerScreen({super.key});

  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen>
    with SingleTickerProviderStateMixin {
  static const double _frameSize = 240;
  static const Color _gold = Color(0xFFFFD700);

  late final AnimationController _scanLine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..repeat();

  final MobileScannerController _camera = MobileScannerController();

  bool _torchOn = false;
  bool _handled = false;
  String? _error;
  int _errorEpoch = 0;

  @override
  void dispose() {
    _scanLine.dispose();
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final frameRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: _frameSize,
      height: _frameSize,
    );

    return Material(
      color: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _camera,
              fit: BoxFit.cover,
              onDetect: _onDetect,
              errorBuilder: (context, error) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '相机不可用：${error.errorCode.name}\n请检查系统相机权限后重试',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _FramePainter(frameRect)),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scanLine,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _ScanLinePainter(
                      frameRect: frameRect,
                      progress: _scanLine.value,
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: 80,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(20),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                child: const Text(
                  '将二维码放入框内',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 120,
            left: 0,
            right: 0,
            child: Text(
              '点击画面自动对焦',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
          ),
          if (_error != null)
            Positioned(
              top: 140,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(fontSize: 14, color: _gold),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 16,
            left: 16,
            child: _circleButton(
              size: 44,
              color: Colors.black.withValues(alpha: 0.5),
              onTap: () =>
                  ref.read(appControllerProvider.notifier).closeQrScanner(),
              child: const Icon(Icons.close, size: 24, color: Colors.white),
            ),
          ),
          Positioned(
            bottom: 60,
            left: 0,
            right: 0,
            child: Center(
              child: _circleButton(
                size: 52,
                color: _torchOn
                    ? _gold.withValues(alpha: 0.8)
                    : Colors.black.withValues(alpha: 0.5),
                onTap: _toggleTorch,
                child: Icon(
                  _torchOn ? Icons.flash_on : Icons.flash_off,
                  size: 26,
                  color: _torchOn ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleButton({
    required double size,
    required Color color,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(child: child),
        ),
      ),
    );
  }

  Future<void> _toggleTorch() async {
    try {
      await _camera.toggleTorch();
      if (!mounted) return;
      setState(() => _torchOn = !_torchOn);
    } catch (_) {
      _showError('无法启动闪光灯');
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    if (capture.barcodes.isEmpty) return;
    final raw = capture.barcodes.first.rawValue;
    if (raw == null) return;

    final text = raw.trim();
    if (!isMacQrPayload(text)) {
      _showError('二维码内容不是有效的 MAC 地址');
      return;
    }

    _handled = true;
    ref.read(appControllerProvider.notifier).onQrScanned(text);
  }

  /// 错误提示 2 秒后自动消失。
  void _showError(String message) {
    final epoch = ++_errorEpoch;
    setState(() => _error = message);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted || epoch != _errorEpoch) return;
      setState(() => _error = null);
    });
  }
}

/// 遮罩 + 取景框 + 金色四角。
class _FramePainter extends CustomPainter {
  _FramePainter(this.frameRect);

  final Rect frameRect;

  static const Color _gold = Color(0xFFFFD700);

  @override
  void paint(Canvas canvas, Size size) {
    final mask = Paint()..color = Colors.black.withValues(alpha: 0.7);
    // 四块矩形围出中间的方形透明区。
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, frameRect.top), mask);
    canvas.drawRect(
        Rect.fromLTRB(0, frameRect.bottom, size.width, size.height), mask);
    canvas.drawRect(
        Rect.fromLTRB(0, frameRect.top, frameRect.left, frameRect.bottom), mask);
    canvas.drawRect(
        Rect.fromLTRB(frameRect.right, frameRect.top, size.width, frameRect.bottom),
        mask);

    const corner = 24.0;
    final paint = Paint()
      ..color = _gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.square;

    final l = frameRect.left, t = frameRect.top;
    final r = frameRect.right, b = frameRect.bottom;

    canvas.drawPath(
      Path()
        ..moveTo(l, t + corner)
        ..lineTo(l, t)
        ..lineTo(l + corner, t),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(r - corner, t)
        ..lineTo(r, t)
        ..lineTo(r, t + corner),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(l, b - corner)
        ..lineTo(l, b)
        ..lineTo(l + corner, b),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(r - corner, b)
        ..lineTo(r, b)
        ..lineTo(r, b - corner),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.frameRect != frameRect;
}

/// 自上而下的扫描线与 36dp 光晕。
class _ScanLinePainter extends CustomPainter {
  _ScanLinePainter({required this.frameRect, required this.progress});

  final Rect frameRect;
  final double progress;

  static const Color _green = Color(0xFF00E676);

  @override
  void paint(Canvas canvas, Size size) {
    final lineY = frameRect.top + frameRect.height * progress;
    const glowHeight = 36.0;
    final glowTop = (lineY - glowHeight / 2)
        .clamp(frameRect.top, frameRect.bottom - glowHeight);

    final glowRect = Rect.fromLTWH(
      frameRect.left,
      glowTop,
      frameRect.width,
      glowHeight,
    );

    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Color(0x2600E676),
          Color(0x9900E676),
          _green,
          Color(0x9900E676),
          Color(0x2600E676),
          Colors.transparent,
        ],
        stops: [0.0, 0.44, 0.47, 0.50, 0.53, 0.56, 1.0],
      ).createShader(glowRect);

    canvas.drawRect(glowRect, paint);
  }

  @override
  bool shouldRepaint(covariant _ScanLinePainter old) =>
      old.progress != progress || old.frameRect != frameRect;
}
