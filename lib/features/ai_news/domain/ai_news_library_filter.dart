import 'ai_news_item.dart';

enum AiNewsReadFilter { all, unread, read }

/*
*资讯库检索过滤器。日期采用半开区间 [publishedAfter, publishedBefore)，
*便于按自然日和预设时间窗口组合。
*/
class AiNewsLibraryFilter {
  const AiNewsLibraryFilter({this.category, this.source, this.publishedAfter, this.publishedBefore, this.read = AiNewsReadFilter.all});

  final AiNewsCategory? category;
  final String? source;
  final DateTime? publishedAfter;
  final DateTime? publishedBefore;
  final AiNewsReadFilter read;

  bool get isActive => category != null || source != null || publishedAfter != null || publishedBefore != null || read != AiNewsReadFilter.all;
}
