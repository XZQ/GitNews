import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../domain/tech_hotspot_models.dart';

class TechHotspotHeatChart extends StatelessWidget {
  const TechHotspotHeatChart({required this.values, this.compact = false, super.key});

  final List<TechHeatPoint> values;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    if (values.isEmpty) {
      return AppCard(
        child: Center(
          child: Text(
            l10n.tr('tech_hotspot.heat.pending'),
            textAlign: TextAlign.center,
            style: AppTypography.bodySmall.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }
    final rawMin = values.map((point) => point.value).reduce((a, b) => math.min(a, b));
    final rawMax = values.map((point) => point.value).reduce((a, b) => math.max(a, b));
    final range = rawMax - rawMin;
    final padding = math.max(5.0, range * 0.12);
    final minY = math.max(0.0, rawMin - padding);
    final maxY = rawMax + padding;
    final labelIndexes = <int>{0, ...List.generate(values.length, (index) => index), values.length - 1}.toList()..sort();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!compact) ...[const Icon(Icons.show_chart_rounded, size: 16, color: AppColors.warning), const SizedBox(width: AppSpacing.sm)],
              Expanded(
                child: Text(
                  l10n.tr('tech_hotspot.heat_chart.title'),
                  style: AppTypography.titleSmall.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700),
                ),
              ),
              Text(l10n.tr('tech_hotspot.heat_chart.peak').replaceAll('{v}', rawMax.toStringAsFixed(0)), style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
          SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
          Expanded(
            child: LineChart(
              LineChartData(
                gridData: const FlGridData(show: false),
                titlesData: const FlTitlesData(show: false),
                borderData: FlBorderData(show: false),
                minY: minY,
                maxY: maxY,
                minX: 0,
                maxX: math.max(1, values.length - 1).toDouble(),
                lineBarsData: [
                  LineChartBarData(
                    isCurved: values.length > 2,
                    curveSmoothness: 0.35,
                    preventCurveOverShooting: true,
                    barWidth: 2.4,
                    color: AppColors.warning,
                    dotData: FlDotData(show: values.length == 1),
                    belowBarData: BarAreaData(show: true, color: AppColors.warning.withValues(alpha: 0.16)),
                    spots: [for (var index = 0; index < values.length; index++) FlSpot(index.toDouble(), values[index].value)],
                  ),
                ],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (spots) => [
                      for (final spot in spots)
                        LineTooltipItem(
                          '${_localizedLabel(values[spot.spotIndex].label, l10n)}\n${spot.y.toStringAsFixed(0)}',
                          AppTypography.labelSmall.copyWith(color: colors.surface, fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [for (final index in labelIndexes) Text(_localizedLabel(values[index].label, l10n), style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant))],
          ),
        ],
      ),
    );
  }

  /* 星期横轴的稳定语义标记,以及旧缓存里中文标签的等价映射。 */
  static const Map<String, String> _weekdayKeys = {
    'mon': 'mon',
    'tue': 'tue',
    'wed': 'wed',
    'thu': 'thu',
    'fri': 'fri',
    'sat': 'sat',
    'sun': 'sun',
    '周一': 'mon',
    '周二': 'tue',
    '周三': 'wed',
    '周四': 'thu',
    '周五': 'fri',
    '周六': 'sat',
    '周日': 'sun',
  };

  /* 兼容新语义标记与旧缓存中的中文标签。 */
  static String _localizedLabel(String raw, AppLocalizations l10n) {
    final weekday = _weekdayKeys[raw];
    return switch (raw) {
      'start' || '起点' => l10n.tr('tech_hotspot.heat_chart.start'),
      'today' || '今日' => l10n.tr('tech_hotspot.heat_chart.today'),
      _ when weekday != null => l10n.tr('tech_hotspot.heat_chart.weekday.$weekday'),
      _ => raw,
    };
  }
}
