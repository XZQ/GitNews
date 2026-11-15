import 'package:flutter/material.dart';

import '../../../../core/i18n/app_localizations.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../domain/ai_news_item.dart';
import 'ai_news_detail_tokens.dart';

/*
*详情页的原始来源入口。
*/
class AiNewsDetailSourceCard extends StatelessWidget {
  const AiNewsDetailSourceCard({required this.item, this.onOpenOriginal, super.key});

  // 当前资讯。
  final AiNewsItem item;

  // 打开原文操作。
  final VoidCallback? onOpenOriginal;

  @override
  /* 构建来源域名与跳转说明。 */
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final host = Uri.tryParse(item.url.isNotEmpty ? item.url : item.permalink)?.host;
    final source = host == null || host.isEmpty ? item.source : host;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: onOpenOriginal,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md2),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.62)),
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(Icons.public_rounded, color: colors.onSurfaceVariant, size: 20),
              ),
              const SizedBox(width: AppSpacing.md2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.tr('ai_news.detail.original_source'), style: AppTypography.reading(AppTypography.labelMicro).copyWith(color: aiNewsDetailMutedColor(context))),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      source,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.mono(AppTypography.bodyLarge).copyWith(color: colors.onSurface, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      '${item.source} · ${l10n.tr('ai_news.detail.view_original')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall.copyWith(color: aiNewsDetailSecondaryColor(context)),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: aiNewsDetailMutedColor(context), size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
