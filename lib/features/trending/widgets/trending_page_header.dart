import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/i18n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/page_header.dart';
import '../application/trending_providers.dart';

/* 
*趋势页顶部条:与其它一级页共享同一规格。
*/
class TrendingPageHeader extends ConsumerWidget {
  const TrendingPageHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final query = ref.watch(trendingSearchQueryProvider);
    return PageHeader(
      icon: Icons.trending_up_rounded,
      iconAccent: AppColors.info,
      title: l10n.tr('trending.title'),
      subtitle: l10n.tr('trending.page_header.subtitle'),
      searchHint: l10n.tr('trending.search_hint'),
      searchValue: query,
      onSearchChanged: (v) => ref.read(trendingSearchQueryProvider.notifier).state = v,
      onSearchSubmitted: (v) {
        ref.read(trendingSearchQueryProvider.notifier).state = v;
        if (v.trim().isEmpty) {
          return;
        }
        context.goNamed('trending_repos');
      },
      actions: [
        HeaderAction(icon: Icons.pie_chart_outline_rounded, tooltip: l10n.tr('trending.language_trend.title'), onPressed: () => context.goNamed('trending_language')),
        HeaderAction(icon: Icons.refresh_rounded, tooltip: l10n.tr('common.refresh'), onPressed: () => refreshTrendingDigest(ref)),
      ],
    );
  }
}
