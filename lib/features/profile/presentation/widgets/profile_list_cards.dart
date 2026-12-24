import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/shared/local_content_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/app_card.dart';

/*
*移动端设置首页的四个个人内容入口。
*
*设计稿把收藏、关注、监控仓库和监控规则收进同一张分组卡片，计数作为弱化的行尾信息，避免多个大卡片打断浏览节奏。
*计数取自本机真实内容状态,不再使用写死的示例数字。
*/
class ProfileOverviewListCard extends ConsumerWidget {
  const ProfileOverviewListCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final content = ref.watch(localContentControllerProvider);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Column(
        children: [
          _OverviewEntry(
            icon: Icons.bookmark_outline_rounded,
            iconColor: Theme.of(context).colorScheme.primary,
            label: l10n.tr('profile.section.collect'),
            count: '${content.bookmarkedRepos.length}',
            routeName: 'profile_collect',
          ),
          const Divider(height: 1),
          _OverviewEntry(
            icon: Icons.person_outline_rounded,
            iconColor: AppColors.success,
            label: l10n.tr('profile.section.developers'),
            count: '${content.followedDevelopers.length}',
            routeName: 'profile_developers',
          ),
          const Divider(height: 1),
          _OverviewEntry(
            icon: Icons.adjust_rounded,
            iconColor: AppColors.info,
            label: l10n.tr('profile.section.monitor_topics'),
            count: '${content.monitoredRepos.length}',
            routeName: 'profile_monitor',
          ),
          const Divider(height: 1),
          _OverviewEntry(icon: Icons.bolt_rounded, iconColor: AppColors.warning, label: l10n.tr('profile.section.monitor_rules'), count: '${content.enabledRuleCount}', routeName: 'profile_rules'),
        ],
      ),
    );
  }
}

/* 单个个人内容入口行。 */
class _OverviewEntry extends StatelessWidget {
  const _OverviewEntry({required this.icon, required this.iconColor, required this.label, required this.count, required this.routeName});

  final IconData icon;
  final Color iconColor;
  final String label;
  final String count;
  final String routeName;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => context.goNamed(routeName),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                label,
                style: AppTypography.titleSmall.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700),
              ),
            ),
            Text(count, style: AppTypography.monoMeta.copyWith(color: colors.onSurfaceVariant)),
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.chevron_right_rounded, size: 16, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
