import '../domain/ai_news_item.dart';
import '../domain/ai_news_library_filter.dart';

/*
*分类 / 来源 / 日期 / 已读过滤条件的 SQL 片段构造器。
*资讯库缓存 DAO 与稍后读 DAO 共用同一份条件,避免两处各抄一份后漂移。
*这里只负责过滤条件;检索语义仍由各 DAO 自己决定:资讯库走 FTS5,稍后读走字面子串。
*/
typedef AiNewsSqlFragment = ({List<String> clauses, List<Object?> args});

class AiNewsFilterQuery {
  const AiNewsFilterQuery._();

  /* 构造字面子串匹配:每个空白分隔的词都要命中标题/副标题/摘要/来源之一。 */
  static AiNewsSqlFragment substringKeyword(String keyword, {String itemPrefix = ''}) {
    final clauses = <String>[];
    final args = <Object?>[];
    const columns = ['title', 'title_en', 'summary', 'source'];
    for (final token in keyword.trim().toLowerCase().split(RegExp(r'\s+'))) {
      if (token.isEmpty) {
        continue;
      }
      clauses.add('(${[for (final column in columns) 'instr(lower($itemPrefix$column), ?) > 0'].join(' OR ')})');
      args.addAll(List.filled(4, token));
    }
    return (clauses: clauses, args: args);
  }

  /*
  *构造分类 / 来源 / 日期 / 已读过滤;[filter.category] 优先于导航分类 [category]。
  *[itemPrefix] 是条目表的列前缀(如 `i.`),[readPrefix] 是已读时间列的前缀(如 `s.`),
  *空串表示不加前缀。占位符按片段出现顺序追加到 args,调用方必须按同样顺序拼接。
  */
  static AiNewsSqlFragment libraryFilters(AiNewsLibraryFilter filter, {AiNewsCategory? category, String itemPrefix = '', String readPrefix = ''}) {
    final clauses = <String>[];
    final args = <Object?>[];
    final selectedCategory = filter.category ?? category;
    if (selectedCategory != null) {
      clauses.add('${itemPrefix}category = ?');
      args.add(selectedCategory.code);
    }
    final source = filter.source?.trim();
    if (source != null && source.isNotEmpty) {
      clauses.add('${itemPrefix}source = ?');
      args.add(source);
    }
    final publishedAfter = filter.publishedAfter;
    if (publishedAfter != null) {
      clauses.add('${itemPrefix}published_at >= ?');
      args.add(publishedAfter.millisecondsSinceEpoch);
    }
    final publishedBefore = filter.publishedBefore;
    if (publishedBefore != null) {
      clauses.add('${itemPrefix}published_at < ?');
      args.add(publishedBefore.millisecondsSinceEpoch);
    }
    if (filter.read == AiNewsReadFilter.unread) {
      clauses.add('${readPrefix}read_at IS NULL');
    } else if (filter.read == AiNewsReadFilter.read) {
      clauses.add('${readPrefix}read_at IS NOT NULL');
    }
    return (clauses: clauses, args: args);
  }
}
