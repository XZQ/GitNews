import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/features/ai_news/data/ai_news_merge.dart';
import 'package:github_news/features/ai_news/domain/ai_news_item.dart';

/*
*标题是最后一级身份:固定栏目(周报、版本公告)会隔期复用同一标题,
*只有发布时间相近的同题条目才是同一事件。
*/
void main() {
  final t0 = DateTime.utc(2026, 7, 14, 9);

  AiNewsItem item(String id, String title, DateTime publishedAt) =>
      AiNewsItem(id: id, category: AiNewsCategory.industry, title: title, titleEn: '', summary: '', source: 'src', url: '', permalink: '', publishedAt: publishedAt, score: 0, selected: false);

  const recurring = 'OpenAI weekly release notes';

  test('same title inside the match window merges into one entry', () {
    final merged = mergeAiNewsItems(
      primary: [item('a', recurring, t0)],
      extras: [
        [item('b', recurring, t0.add(const Duration(hours: 47)))],
      ],
    );
    expect(merged, hasLength(1));
  });

  test('same title weeks apart are different articles and both survive', () {
    final later = t0.add(const Duration(days: 21));
    final merged = mergeAiNewsItems(
      primary: [item('a', recurring, t0)],
      extras: [
        [item('b', recurring, later)],
      ],
    );
    expect(merged.map((entry) => entry.id), ['b', 'a']);
  });

  test('explicit identities still merge regardless of time', () {
    // 同一 id / 同一原文链接即使时间字段被源写错,也仍是同一条。
    final later = t0.add(const Duration(days: 60));
    final merged = mergeAiNewsItems(
      primary: [item('a', recurring, t0)],
      extras: [
        [item('a', 'Different title entirely', later)],
      ],
    );
    expect(merged, hasLength(1));
  });
}
