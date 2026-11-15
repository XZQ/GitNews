import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/app_localizations.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../features/trending/application/trending_providers.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/home_section_preview_card.dart';
import '../../../shared/widgets/repo_growth_chart.dart';
import '../../../shared/widgets/section_header.dart';
import '../widgets/home_ai_hot_topics_card.dart';
import '../widgets/home_topics_panel.dart';
import 'home_chart_widgets.dart';

/*
*Home medium (600–1024) 分支:当前热点 + 真实 Star 趋势图 + 主题/贡献者。
*只渲染真实数据组件;旧版归档的伪造指标行与「今日」卡片栈已移除,
*不再把写死的示例数字混入真实数据。
*/
class HomeTabletBody extends StatelessWidget {
  const HomeTabletBody({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      children: const [
        HomeAiHotTopicsCard(),
        SizedBox(height: AppSpacing.lg),
        _TrendingChartCard(),
        SizedBox(height: AppSpacing.lg),
        HomeTopicsPanel(),
      ],
    );
  }
}

/*
*真实 Star 趋势图卡:数据来自 GitHub 热榜聚合,失败时显示错误态与重试。
*/
class _TrendingChartCard extends ConsumerStatefulWidget {
  const _TrendingChartCard();

  @override
  ConsumerState<_TrendingChartCard> createState() => _TrendingChartCardState();
}

class _TrendingChartCardState extends ConsumerState<_TrendingChartCard> {
  int _chartWindow = 7;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(trendingDigestProvider);
    final digest = async.value;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SectionHeader(title: l10n.tr('growth.title'), subtitle: l10n.tr('growth.subtitle')),
              ),
              ChartWindowSegmented(value: _chartWindow, onChanged: (v) => setState(() => _chartWindow = v)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (async.hasError && digest == null)
            PreviewErrorRow(
              onRetry: () {
                ref.invalidate(trendingDigestResultProvider);
                ref.invalidate(trendingDigestProvider);
              },
            )
          else
            RepoGrowthChart(repos: digest?.allRepos ?? const [], days: _chartWindow, height: 180),
        ],
      ),
    );
  }
}
