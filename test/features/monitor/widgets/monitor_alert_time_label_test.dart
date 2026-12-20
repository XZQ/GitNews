import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/i18n/app_localizations.dart';
import 'package:github_news/features/monitor/domain/entities.dart';
import 'package:github_news/features/monitor/widgets/monitor_alert_list_tile.dart';

/*
*监控告警相对时间的本地化回归测试。
*
*此前 `AlertEntity.time` 在数据层用硬编码中文预格式化并写入缓存,英文界面
*也会显示「3 小时前」;现在改为展示层按观测时间即时取词。
*/
void main() {
  Future<String> labelFor(WidgetTester tester, Locale locale, AlertEntity alert) async {
    late String label;
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: Builder(
          builder: (context) {
            label = monitorAlertTimeLabel(context, alert);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    // 本地化委托异步加载,首帧后才构建 home。
    await tester.pumpAndSettle();
    return label;
  }

  AlertEntity observed(DateTime? observedAt) => AlertEntity(repoFullName: 'openai/codex', metric: 'stars', value: '+200', severity: AlertSeverity.info, observedAt: observedAt);

  testWidgets('告警相对时间跟随界面语言而不是写死中文', (tester) async {
    final alert = observed(DateTime.now().subtract(const Duration(hours: 3, minutes: 30)));

    expect(await labelFor(tester, const Locale('zh', 'CN'), alert), '3 小时前');
    expect(await labelFor(tester, const Locale('en', 'US'), alert), '3 hours ago');
  });

  testWidgets('缺少观测时间的告警返回空串而不是占位文案', (tester) async {
    expect(await labelFor(tester, const Locale('zh', 'CN'), observed(null)), '');
  });
}
