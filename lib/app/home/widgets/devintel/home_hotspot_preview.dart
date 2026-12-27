import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../features/tech_hotspot/application/tech_hotspot_providers.dart';
import '../../../../features/tech_hotspot/domain/tech_hotspot_models.dart';
import '../../../../shared/utils/format_signed_delta.dart';
import '../../../../shared/widgets/home_section_preview_card.dart';

/* 
*首页 AI 雷达 Top N 预览。
*/
class HomeHotspotPreview extends ConsumerWidget {
  const HomeHotspotPreview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(techHotspotDigestProvider);
    final items = state.maybeWhen(data: (digest) => digest.topics.take(4).toList(), orElse: () => const <TechTopic>[]);
    return HomeSectionPreviewCard<TechTopic>(
      title: l10n.tr('home.section.hotspot.title'),
      subtitle: l10n.tr('home.section.hotspot.subtitle'),
      accentColor: AppColors.danger,
      icon: Icons.whatshot_rounded,
      path: '/tech_hotspot',
      items: items,
      hasError: state.hasError,
      onRetry: () {
        ref.invalidate(techHotspotDigestResultProvider);
        ref.invalidate(techHotspotDigestProvider);
      },
      tileBuilder: (context, item, index) => PreviewRow(
        rank: '${index + 1}',
        rankColor: _heatColor(item.heat),
        title: l10n.trOrFallback(item.nameKey, item.name),
        subtitle: '${item.category} · ${item.relatedRepos} ${l10n.tr('home.section.hotspot.meta_suffix')}',
        meta: '${formatSignedDelta(item.growth)}%',
        onTap: () => context.goNamed('home_tech_hotspot_detail', pathParameters: {'id': item.id}),
      ),
    );
  }

  static Color _heatColor(int heat) {
    if (heat >= 90) {
      return AppColors.danger;
    }
    if (heat >= 75) {
      return AppColors.warning;
    }
    return AppColors.info;
  }
}
