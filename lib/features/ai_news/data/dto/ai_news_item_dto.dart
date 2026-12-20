import '../../../../core/utils/app_logger.dart';
import '../../domain/ai_news_item.dart';
import 'ai_news_category_codec.dart';

/*
*`/api/public/items` 单条响应 DTO。
*字段一律宽松解码:类型不符时回退默认值,单条坏数据不升级为整页解析失败。
*/
class AiNewsItemDto {
  const AiNewsItemDto({
    required this.id,
    required this.title,
    required this.titleEn,
    required this.url,
    required this.permalink,
    required this.source,
    required this.publishedAt,
    required this.summary,
    required this.category,
    required this.score,
    required this.selected,
    required this.attributionSource,
  });

  factory AiNewsItemDto.fromJson(Map<String, Object?> json) {
    final rawCategory = json['category'];
    return AiNewsItemDto(
      id: _lenientString(json['id']),
      title: _lenientString(json['title']),
      titleEn: _lenientString(json['title_en']),
      url: _lenientString(json['url']),
      permalink: _lenientString(json['permalink']),
      source: _lenientString(json['source']),
      publishedAt: _parseTime(json['publishedAt']),
      summary: _lenientString(json['summary']),
      category: rawCategory is String ? rawCategory : 'industry',
      score: _lenientInteger(json['score']),
      selected: _lenientBoolean(json['selected']),
      attributionSource: _attributionSource(json['attribution']),
    );
  }

  final String id;
  final String title;
  final String titleEn;
  final String url;
  final String permalink;
  final String source;
  final DateTime publishedAt;
  final String summary;
  final String category;
  final int score;
  final bool selected;

  // API 返回的聚合方署名。
  final String attributionSource;

  /* 转为领域条目;未知分类编码回退「行业」并告警。 */
  AiNewsItem toDomain() {
    return AiNewsItem(
      id: id,
      category: AiNewsCategoryCodec.decode(category, op: 'toDomain'),
      title: title,
      titleEn: titleEn,
      summary: summary,
      source: source,
      url: url,
      permalink: permalink,
      publishedAt: publishedAt,
      score: score,
      selected: selected,
      attributionSource: attributionSource,
    );
  }
}

/*
*`/api/public/items` 顶层响应 DTO。
*条目逐条解码:缺 id 或读取时抛错的坏条目跳过——响应此时已作为实时快照落盘,
*不能让一条坏数据把整页主源打成解析失败。
*/
class AiNewsListResponseDto {
  const AiNewsListResponseDto({required this.hasNext, required this.items, this.nextCursor});

  factory AiNewsListResponseDto.fromJson(Map<String, Object?> json) {
    final list = json['items'];
    return AiNewsListResponseDto(hasNext: _lenientBoolean(json['hasNext']), nextCursor: _cursor(json['nextCursor']), items: list is List ? _decodeItems(list) : const []);
  }

  final bool hasNext;
  final String? nextCursor;
  final List<AiNewsItemDto> items;

  /* 转为领域分页结果;只包含本页实际解码成功的条目。 */
  AiNewsDigest toDomain() => AiNewsDigest(items: items.map((e) => e.toDomain()).toList(growable: false), hasNext: hasNext, nextCursor: nextCursor);

  /* 读取分页游标:仅非空字符串有效,其余类型视为没有下一页。 */
  static String? _cursor(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;

  /* 逐条解码:缺 id 或读取时抛错的条目跳过,只丢单条而不毁掉整页。 */
  static List<AiNewsItemDto> _decodeItems(List<Object?> rawItems) {
    // 本页被跳过的条目数(缺 id / 读取抛错)与最后一次错误的类型,均不含条目内容。
    var missingId = 0;
    var failed = 0;
    var lastError = '';
    final items = <AiNewsItemDto>[];
    for (final raw in rawItems) {
      try {
        final json = raw is Map<String, Object?> ? raw : null;
        final id = json?['id'];
        if (json != null && id is String && id.isNotEmpty) {
          items.add(AiNewsItemDto.fromJson(json));
          continue;
        }
        missingId++;
      } catch (error) {
        failed++;
        lastError = error.runtimeType.toString();
      }
    }
    if (missingId + failed > 0) {
      AppLogger.warn('aiNews.itemsSkipped', meta: {'op': 'decodeItems', 'missingId': missingId, 'failed': failed, 'error': lastError});
    }
    return List.unmodifiable(items);
  }
}

/* 宽松读取字符串:仅接受字符串,其余类型回退空串。 */
String _lenientString(Object? raw) => raw is String ? raw : '';

/* 宽松读取整数:接受数值与数字字符串,其余回退 0。 */
int _lenientInteger(Object? raw) => switch (raw) {
  final num value => value.toInt(),
  final String value => int.tryParse(value.trim()) ?? 0,
  _ => 0,
};

/* 宽松读取布尔:接受 bool、数值(非 0 为真)与 true/false 字符串,其余回退 false。 */
bool _lenientBoolean(Object? raw) => switch (raw) {
  final bool value => value,
  final num value => value != 0,
  final String value => value.trim().toLowerCase() == 'true',
  _ => false,
};

/* 读取 API 聚合方署名;结构不完整时回退空串。 */
String _attributionSource(Object? raw) {
  if (raw is Map && raw['source'] is String) {
    return raw['source']! as String;
  }
  return '';
}

/* 解析发布时间;缺失或无法解析时回退共享的 UTC 纪元哨兵。 */
DateTime _parseTime(Object? raw) {
  if (raw is! String || raw.isEmpty) {
    return aiNewsEpochSentinel;
  }
  return DateTime.tryParse(raw) ?? aiNewsEpochSentinel;
}
