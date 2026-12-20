import '../../../core/domain/data_freshness.dart';
import 'ai_news_item.dart';

/* 
*AI 动态数据仓库。
*远端实现:`RemoteAiNewsRepository` → `https://aihot.virxact.com/api/public/items`。
*/
abstract interface class AiNewsRepository {
  /*
  *拉取精选条目列表。
  *- [category]:为 null 时返回全部分类;否则服务端按 `?category=<code>` 过滤
  *- [cursor]:分页游标(上一页返回的 [AiNewsDigest.nextCursor])
  *- [force]:显式刷新，跳过 TTL，保留 ETag/Last-Modified 条件验证与失败缓存回退
  */
  Future<DataResult<AiNewsDigest>> fetchItems({AiNewsCategory? category, String? cursor, bool force = false});
}
