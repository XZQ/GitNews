import 'package:flutter/material.dart';

import '../../../core/theme/app_typography.dart';
import '../domain/entities.dart';

/* 
*语言占比环形图。
*
*中心洞口展示占比最高的语言及其百分比,数值完全来自 [data];列表为空时
*只绘制底洞,不显示任何与数据无关的示例数字。
*/
class LanguageDonutChart extends StatelessWidget {
  const LanguageDonutChart({required this.data, required this.holeColor, super.key});

  final List<LanguageEntity> data;
  final Color holeColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: CustomPaint(
        painter: _DonutPainter(data: data, holeColor: holeColor),
        child: data.isEmpty ? const SizedBox.shrink() : _DonutCenter(leading: data.reduce((a, b) => a.percent >= b.percent ? a : b)),
      ),
    );
  }
}

/*
*环形图中心:领先语言的占比与名称。
*/
class _DonutCenter extends StatelessWidget {
  const _DonutCenter({required this.leading});

  final LanguageEntity leading;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${leading.percent.toStringAsFixed(1)}%', style: AppTypography.displayMedium.copyWith(color: Theme.of(context).colorScheme.onSurface)),
          const SizedBox(height: 2),
          SizedBox(
            width: 96,
            child: Text(
              leading.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.labelMedium.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.data, required this.holeColor});
  final List<LanguageEntity> data;
  final Color holeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2 - 12;
    final center = Offset(size.width / 2, size.height / 2);
    var start = -3.14159 / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    for (final l in data) {
      final sweep = (l.percent / 100) * 6.28318;
      paint.color = Color(l.accentArgb);
      final path = Path()
        ..addArc(Rect.fromCircle(center: center, radius: radius), start, sweep)
        ..lineTo(center.dx, center.dy)
        ..close();
      canvas.drawPath(path, paint);
      start += sweep;
    }
    paint.color = holeColor;
    canvas.drawCircle(center, radius * 0.62, paint);
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.data != data || old.holeColor != holeColor;
}
