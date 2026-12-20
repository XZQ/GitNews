import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/features/ai_news/application/ai_news_providers.dart';
import 'package:github_news/features/ai_news/domain/ai_hot_daily.dart';
import 'package:github_news/features/ai_news/domain/ai_hot_repository.dart';
import 'package:mocktail/mocktail.dart';

class _MockAiHotRepository extends Mock implements AiHotRepository {}

/*
*指定日期日报的手动刷新。
*
*此前刷新按钮只是 invalidate provider,重新构建时仍按 TTL 命中缓存,
*用户看到的是转一圈后又拿回同一份日报。
*/
void main() {
  test('刷新 tick 自增后强制回源一次,随后恢复为非强制', () async {
    final repository = _MockAiHotRepository();
    final report = AiHotDailyReport(
      date: '2026-07-18',
      generatedAt: DateTime.utc(2026, 7, 18, 1),
      windowStart: DateTime.utc(2026, 7, 17),
      windowEnd: DateTime.utc(2026, 7, 18),
      sections: const [],
      flashes: const [],
    );
    when(() => repository.fetchDaily('2026-07-18', force: any(named: 'force'))).thenAnswer((_) async => DataResult(data: report, freshness: DataFreshness.live));
    final container = ProviderContainer(overrides: [aiHotRepositoryProvider.overrideWithValue(repository)]);
    addTearDown(container.dispose);
    // autoDispose provider 需要有订阅方,否则两次读取之间会被回收。
    final subscription = container.listen(aiHotDailyProvider('2026-07-18'), (_, _) {});
    addTearDown(subscription.close);

    await container.read(aiHotDailyProvider('2026-07-18').future);
    verifyNever(() => repository.fetchDaily('2026-07-18', force: true));

    container.read(aiHotDailyRefreshTickProvider('2026-07-18').notifier).state++;
    await container.read(aiHotDailyProvider('2026-07-18').future);

    verify(() => repository.fetchDaily('2026-07-18', force: true)).called(1);
    expect(container.read(aiHotDailyRefreshTickProvider('2026-07-18')), 0, reason: '强制只生效一次,之后的重建仍走 TTL 缓存');
  });
}
