import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../features/ai_news/application/ai_news_providers.dart';
import '../../../../features/ai_news/domain/ai_news_item.dart';
import '../../../../features/ai_news/presentation/widgets/ai_news_category_style.dart';
import '../../../../shared/widgets/data_provenance_badge.dart';
import '../../../../shared/widgets/home_section_preview_card.dart';

/* 
*首页 AI 动态 Top N 预览。
*数据来自 [aiNewsItemsNotifierProvider](远端 aihot.virxact.com);加载中显示空列表占位。
*/
class HomeAiNewsPreview extends ConsumerWidget {
  const HomeAiNewsPreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(aiNewsItemsNotifierProvider);
    final freshness = ref.watch(aiNewsFreshnessProvider);
    final items = async.value?.take(4).toList() ?? const <AiNewsItem>[];
    return HomeSectionPreviewCard<AiNewsItem>(
      title: l10n.tr('home.section.ai_news.title'),
      subtitle: l10n.tr('home.section.ai_news.subtitle'),
      accentColor: Theme.of(context).colorScheme.primary,
      icon: Icons.auto_awesome_rounded,
      path: '/ai_news',
      trailing: DataFreshnessBadge(freshness: freshness),
      items: items,
      hasError: async.hasError,
      onRetry: () => ref.invalidate(aiNewsItemsNotifierProvider),
      tileBuilder: (context, item, index) => PreviewRow(
        rank: '${index + 1}',
        rankColor: aiNewsCategoryColor(item.category),
        title: item.titleForLanguage(l10n.locale.languageCode),
        subtitle: '${item.source} · ${l10n.tr(item.category.labelKey)}',
        meta: '${item.score}',
        onTap: () => context.goNamed('ai_news'),
      ),
    );
  }
}
