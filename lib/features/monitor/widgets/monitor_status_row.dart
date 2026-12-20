import 'package:flutter/material.dart';

import '../../../core/i18n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/adaptive_metric_grid.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/entities.dart';

/*
*监控页顶部的四个状态计数卡。
*
*只展示有真实数据来源的计数;此前每张卡还带一行「变化」增量,但增量在
*生产代码里恒为 0、从未显示,已随字段一并删除。
*/
class MonitorStatusRow extends StatelessWidget {
  const MonitorStatusRow({required this.stats, super.key});

  // 当前监控摘要的计数。
  final MonitorStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return AdaptiveMetricGrid(
      children: [
        _MonitorStatusCard(label: l10n.tr('monitor.status.monitored'), value: '${stats.monitoredCount}', icon: Icons.visibility_outlined, color: colors.primary),
        _MonitorStatusCard(label: l10n.tr('monitor.status.unread'), value: '${stats.unreadAlertCount}', icon: Icons.error_outline, color: AppColors.warning),
        _MonitorStatusCard(label: l10n.tr('monitor.status.triggered_today'), value: '${stats.triggeredTodayCount}', icon: Icons.bolt_rounded, color: AppColors.info),
        _MonitorStatusCard(label: l10n.tr('monitor.status.total_alerts'), value: '${stats.totalAlertCount}', icon: Icons.history_rounded, color: AppColors.success),
      ],
    );
  }
}

/*
*单个状态计数卡:名称、数值与语义标签。
*/
class _MonitorStatusCard extends StatelessWidget {
  const _MonitorStatusCard({required this.label, required this.value, required this.icon, required this.color});

  // 计数名称。
  final String label;

  // 计数值文本。
  final String value;

  // 计数图标。
  final IconData icon;

  // 强调色;数值为 0 时退回弱化色。
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: '$label $value',
      child: ExcludeSemantics(
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 16),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm2),
              SizedBox(
                width: double.infinity,
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(value, maxLines: 1, style: AppTypography.monoDisplay.copyWith(color: value == '0' ? colors.onSurfaceVariant : color)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
