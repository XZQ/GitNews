import '../../../core/config/api_endpoints_config.dart';
import '../../../core/domain/data_freshness.dart';
import '../../../core/github/github_resource_cache.dart';
import '../domain/discover_entities.dart';
import 'discover_cache_codec.dart';

class DiscoverProfileClient {
  const DiscoverProfileClient(this._resources);

  final GitHubResourceCache _resources;

  /*
  *拉取开发者 / 组织资料。[fallbackToCache] 供没有自己缓存层的资料详情开启:
  *离线时退回上一次成功的快照并标记为陈旧;白名单批量补全仍按失败上报,
  *由发现页整体回退它自己的过期缓存。
  */
  Future<DataResult<DiscoverProfileEntity>> fetch(String login, DiscoverProfileKind kind, {bool fallbackToCache = false}) async {
    final result = await _resources.getObject(url: ApiEndpointsConfig.githubPublicUserPath(login), fallbackToCache: fallbackToCache);
    return result.map((data) => DiscoverCacheCodec.profileFromJson(data, kind));
  }
}
