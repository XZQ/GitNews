import 'package:flutter/material.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/breakpoint.dart';

/* 
*一天分组头:`今天 / 昨天 / M月d日` + 条目数。
*/
class AiNewsDayHeader extends StatelessWidget {
  const AiNewsDayHeader({required this.date, required this.itemCount, this.labelOverride, super.key});

  final DateTime date;
  final int itemCount;
  final String? labelOverride;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final isCompact = Breakpoints.isCompact(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // 按日历日回退一天;减 24 小时在夏令时切换日会落到前一天的 23:00。
    final yesterday = DateTime(now.year, now.month, now.day - 1);

    final String label;
    if (date == today) {
      label = l10n.tr('common.today');
    } else if (date == yesterday) {
      label = l10n.tr('ai_news.yesterday');
    } else {
      label = l10n.tr('ai_news.date_md').replaceAll('{m}', '${date.month}').replaceAll('{d}', '${date.day}');
    }

    // 移动端按设计稿只保留「日期 + 条数」:左侧色条和右侧列表图标在窄屏上
    // 是纯装饰,去掉后分组头与下方列表卡的左边界能直接对齐。
    return Padding(
      padding: EdgeInsets.only(top: isCompact ? AppSpacing.lg : AppSpacing.lg, bottom: AppSpacing.sm),
      child: Row(
        children: [
          if (!isCompact) ...[
            Container(
              width: AppRadius.bar,
              height: 14,
              decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(AppRadius.xs)),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Text(
            labelOverride ?? label,
            style: (isCompact ? AppTypography.titleLarge : AppTypography.titleSmall).copyWith(color: colors.onSurface, fontWeight: FontWeight.w800),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text('$itemCount ${l10n.tr('ai_news.day_count_suffix')}', style: AppTypography.monoMeta.copyWith(color: colors.onSurfaceVariant)),
        ],
      ),
    );
  }
}
