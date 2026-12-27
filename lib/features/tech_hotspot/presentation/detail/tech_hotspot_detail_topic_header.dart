import 'package:flutter/material.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/utils/format_signed_delta.dart';
import '../../../../shared/widgets/gradient_hero_header.dart';
import '../../domain/tech_hotspot_models.dart';

Color techHeatColor(int heat) {
  if (heat >= 90) {
    return AppColors.danger;
  }
  if (heat >= 75) {
    return AppColors.warning;
  }
  return AppColors.info;
}

class TechHotspotDetailTopicHeader extends StatelessWidget {
  const TechHotspotDetailTopicHeader({required this.topic, super.key});

  final TechTopic topic;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final heatColor = techHeatColor(topic.heat);
    return GradientHeroHeader(
      accent: heatColor,
      title: l10n.trOrFallback(topic.nameKey, topic.name),
      titleStyle: AppTypography.headlineMedium,
      badges: [
        HeroBadge(label: topic.category, color: heatColor),
        HeroBadge(label: l10n.tr('tech_hotspot.detail.heat_value').replaceAll('{heat}', topic.heat.toString()), color: heatColor, icon: Icons.local_fire_department_rounded),
      ],
      trailing: Wrap(
        spacing: AppSpacing.lg,
        runSpacing: AppSpacing.sm,
        children: [
          _MetricTile(
            icon: topic.growth >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            label: l10n.tr('tech_hotspot.detail.metric.weekly'),
            value: '${formatSignedDelta(topic.growth)}%',
          ),
          _MetricTile(icon: Icons.forum_rounded, label: l10n.tr('tech_hotspot.detail.metric.discussion'), value: '${topic.mentions}'),
          _MetricTile(icon: Icons.book_outlined, label: l10n.tr('tech_hotspot.detail.metric.repos'), value: '${topic.relatedRepos}'),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.xs),
        Text('$label · ', style: AppTypography.labelMedium.copyWith(color: colors.onSurfaceVariant)),
        Text(
          value,
          style: AppTypography.labelMedium.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
