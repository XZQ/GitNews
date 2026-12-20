import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/domain/repo_entity.dart';
import 'package:github_news/features/trending/widgets/language_donut_chart.dart';

/*
*语言占比环形图中心的回归测试。
*
*此前中心洞口使用与数据无关的示例默认值「2.36M / 总 Star 增长」,在语言趋势页
*上被当成真实指标展示;现在只显示来自数据的领先语言与占比。
*/
void main() {
  LanguageEntity language(String name, double percent) => LanguageEntity(name: name, percent: percent, delta: 0, accentArgb: 0xFF3572A5);

  testWidgets('中心显示占比最高的语言及其百分比', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LanguageDonutChart(data: [language('TypeScript', 28.5), language('Python', 42.1), language('Rust', 29.4)], holeColor: Colors.white),
        ),
      ),
    );

    expect(find.text('42.1%'), findsOneWidget);
    expect(find.text('Python'), findsOneWidget);
    expect(find.text('2.36M'), findsNothing);
    expect(find.text('总 Star 增长'), findsNothing);
  });

  testWidgets('没有语言数据时不显示任何中心文案', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LanguageDonutChart(data: [], holeColor: Colors.white),
        ),
      ),
    );

    expect(find.byType(Text), findsNothing);
  });
}
