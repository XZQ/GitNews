import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/i18n/app_localizations.dart';
import 'package:github_news/core/i18n/relative_time_formatter.dart';

/*
*相对时间文案的边界测试。
*
*此前英文只有复数文案,会出现「1 minutes ago」;现在 1 分钟/小时/天使用单数。
*/
void main() {
  final now = DateTime(2026, 12, 20, 12, 0, 0);
  final zh = AppLocalizations(const Locale('zh', 'CN'));
  final en = AppLocalizations(const Locale('en', 'US'));

  String at(AppLocalizations l10n, Duration ago) => formatRelativeTime(l10n, now.subtract(ago), now: now);

  test('不足 1 分钟或未来时间显示刚刚', () {
    expect(at(en, const Duration(seconds: 59)), 'Just now');
    expect(at(zh, const Duration(seconds: 59)), '刚刚');
    expect(at(en, const Duration(minutes: -5)), 'Just now');
  });

  test('英文在 1 分钟/小时/天时使用单数', () {
    expect(at(en, const Duration(minutes: 1)), '1 minute ago');
    expect(at(en, const Duration(minutes: 5)), '5 minutes ago');
    expect(at(en, const Duration(hours: 1)), '1 hour ago');
    expect(at(en, const Duration(hours: 3, minutes: 30)), '3 hours ago');
    expect(at(en, const Duration(days: 1)), '1 day ago');
    expect(at(en, const Duration(days: 6, hours: 23)), '6 days ago');
  });

  test('中文单复数文案一致,超过 7 天退回本地日期', () {
    expect(at(zh, const Duration(minutes: 1)), '1 分钟前');
    expect(at(zh, const Duration(days: 1)), '1 天前');
    expect(at(zh, const Duration(days: 8)), '2026-12-12');
    expect(at(en, const Duration(days: 8)), '2026-12-12');
  });
}
