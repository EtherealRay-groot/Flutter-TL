import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/scan/scan_filter.dart';
import '../../state/app_controller.dart';

/// 扫描列表的筛选面板：MAC / Major / Minor 三个输入框 + RSSI 滑杆。
///
/// 与参考工程 tag_app 的交互保持一致：标题行可折叠，右侧显示当前可见设备数，
/// 展开后逐项编辑。RSSI 在拖动结束才写回控制器，避免每一帧都重算列表。
class FilterPanel extends ConsumerWidget {
  const FilterPanel({
    super.key,
    required this.expanded,
    required this.onToggle,
    required this.deviceCount,
  });

  final bool expanded;
  final VoidCallback onToggle;

  /// 当前通过 MAC / Major / Minor 过滤后的设备数。
  final int deviceCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final c = ref.read(appControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.search, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('筛选', style: theme.textTheme.labelMedium),
                  ),
                  Text(
                    '$deviceCount 个设备',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    expanded ? '▲' : '▼',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 0.5, thickness: 0.5, color: scheme.outlineVariant),
            const SizedBox(height: 4),
            _field(
              value: state.filter.mac,
              hint: '筛选 MAC 地址',
              onChanged: c.setFilterMac,
            ),
            _field(
              value: state.filter.major,
              hint: '筛选 Major',
              keyboardType: TextInputType.number,
              onChanged: c.setFilterMajor,
            ),
            _field(
              value: state.filter.minor,
              hint: '筛选 Minor',
              keyboardType: TextInputType.number,
              onChanged: c.setFilterMinor,
            ),
            _RssiSlider(
              value: state.filter.rssi.toDouble(),
              onChanged: (v) => c.setRssiFilter(v.round()),
            ),
            if (state.filter.isActive)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    c.setFilterMac('');
                    c.setFilterMajor('');
                    c.setFilterMinor('');
                    c.setRssiFilter(ScanFilter.rssiDefault);
                  },
                  icon: const Icon(Icons.filter_alt_off, size: 16),
                  label: const Text('清除筛选'),
                ),
              ),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }

  Widget _field({
    required String value,
    required String hint,
    required void Function(String) onChanged,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: _FilterField(
        value: value,
        hint: hint,
        keyboardType: keyboardType,
        onChanged: onChanged,
      ),
    );
  }
}

/// 单行筛选输入框。
///
/// 自己持有 controller，并在外部值变化（扫码回填、清除按钮）时同步，
/// 避免每次 build 新建 controller 导致的光标跳动与泄漏。
class _FilterField extends StatefulWidget {
  const _FilterField({
    required this.value,
    required this.hint,
    required this.onChanged,
    this.keyboardType,
  });

  final String value;
  final String hint;
  final void Function(String) onChanged;
  final TextInputType? keyboardType;

  @override
  State<_FilterField> createState() => _FilterFieldState();
}

class _FilterFieldState extends State<_FilterField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _FilterField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      controller: _controller,
      keyboardType: widget.keyboardType,
      style: theme.textTheme.bodySmall,
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        hintStyle: theme.textTheme.bodySmall,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        suffixIcon: widget.value.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close, size: 16),
                tooltip: '清除',
                onPressed: () => widget.onChanged(''),
              ),
      ),
      onChanged: widget.onChanged,
    );
  }
}

/// 自绘 RSSI 滑杆：0..60 → -40..-100 dBm。
class _RssiSlider extends StatefulWidget {
  const _RssiSlider({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_RssiSlider> createState() => _RssiSliderState();
}

class _RssiSliderState extends State<_RssiSlider> {
  late double _value = widget.value;

  int get _rssiLabel => -(_value.round() + 40);

  @override
  void didUpdateWidget(covariant _RssiSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && widget.value != _value) {
      _value = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text('RSSI $_rssiLabel', style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) => _update(d.localPosition.dx, width),
                  onHorizontalDragUpdate: (d) => _update(d.localPosition.dx, width),
                  onHorizontalDragEnd: (_) => widget.onChanged(_value),
                  child: SizedBox(
                    height: 32,
                    child: CustomPaint(
                      painter: _RssiSliderPainter(
                        value: _value,
                        max: ScanFilter.rssiSliderMax.toDouble(),
                        activeColor: theme.colorScheme.primary,
                        trackColor: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _update(double dx, double width) {
    const padding = 8.0;
    final usable = (width - padding * 2).clamp(1.0, double.infinity);
    final ratio = ((dx - padding) / usable).clamp(0.0, 1.0);
    setState(() => _value = ratio * ScanFilter.rssiSliderMax);
  }
}

class _RssiSliderPainter extends CustomPainter {
  _RssiSliderPainter({
    required this.value,
    required this.max,
    required this.activeColor,
    required this.trackColor,
  });

  final double value;
  final double max;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padding = 8.0;
    final y = size.height / 2;
    final start = Offset(padding, y);
    final end = Offset(size.width - padding, y);

    final track = Paint()
      ..color = trackColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, end, track);

    final ratio = max == 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    final dotX = padding + (size.width - padding * 2) * ratio;
    final active = Paint()
      ..color = activeColor.withValues(alpha: 0.5)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, Offset(dotX, y), active);

    canvas.drawCircle(Offset(dotX, y), 5, Paint()..color = activeColor);
  }

  @override
  bool shouldRepaint(covariant _RssiSliderPainter old) =>
      old.value != value || old.activeColor != activeColor;
}
