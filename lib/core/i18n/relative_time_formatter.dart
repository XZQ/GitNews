import 'app_localizations.dart';

/*
*把发生时间格式化为本地化相对时间。
*
*不足 1 分钟或来自未来的时间显示「刚刚」;1 分钟/小时/天使用单数文案,
*避免英文出现「1 minutes ago」;超过 7 天退回本地日期。
*/
String formatRelativeTime(AppLocalizations l10n, DateTime occurredAt, {DateTime? now}) {
  final localTime = occurredAt.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final difference = current.difference(localTime);
  if (difference.isNegative || difference.inMinutes < 1) {
    return l10n.tr('time.just_now');
  }
  if (difference.inHours < 1) {
    return l10n.tr(difference.inMinutes == 1 ? 'time.minute_ago' : 'time.minutes_ago').replaceAll('{n}', '${difference.inMinutes}');
  }
  if (difference.inDays < 1) {
    return l10n.tr(difference.inHours == 1 ? 'time.hour_ago' : 'time.hours_ago').replaceAll('{n}', '${difference.inHours}');
  }
  if (difference.inDays < 7) {
    return l10n.tr(difference.inDays == 1 ? 'time.day_ago' : 'time.days_ago').replaceAll('{n}', '${difference.inDays}');
  }
  String two(int value) => value.toString().padLeft(2, '0');
  return '${localTime.year}-${two(localTime.month)}-${two(localTime.day)}';
}
