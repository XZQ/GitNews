import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/cache_ttl_config.dart';
import '../../../core/domain/data_freshness.dart';
import '../../../core/utils/app_logger.dart';
import '../data/ai_news_seed_data.dart';
import '../domain/ai_news_item.dart';
import 'ai_news_providers.dart';

// 单次向用户暴露的条目数(分页步长)。
const int aiNewsPageSize = 10;

// 触底预加载阈值:剩余滚动距离(px)低于此值时立即拉取下一页。
// 单卡约 168px,3 条约 504px;取整 520 留一点提前量。
const double aiNewsLoadMoreScrollPixels = 520;

// 条目列表(分页 + 触底加载 + 本地缓存优先)。
// 加载流程(两阶段):
// 1. **Phase A(立即可渲染)**:从 [AiNewsCacheDao] 读缓存,有数据立即
// `state = AsyncData(...)`,UI 不出现骨架屏
// 2. **Phase B(后台静默)**:若 cache_meta 判定已过期(或从未拉取),
// 静默发起远端请求;成功后刷新 buffer + state + DB;失败保持现状
// 切换分类会触发 [ref.watch] 重建 → 状态自动重置。
final aiNewsItemsNotifierProvider = AsyncNotifierProvider.autoDispose<AiNewsItemsNotifier, List<AiNewsItem>>(AiNewsItemsNotifier.new);

/*
*资讯条目分页加载器:两阶段缓存优先 + 触底增量。
*
*代际令牌 [_generation] 让未完成的旧请求在 resolve 后识别「我已被新分类
*  覆盖」, [_fetching] 仅阻止同 cursor 并发请求,不阻塞 buffer 切片。
*/
class AiNewsItemsNotifier extends AsyncNotifier<List<AiNewsItem>> {
  List<AiNewsItem> _buffer = const [];
  String? _nextCursor;
  bool _hasApiMore = true;
  // 仅用于阻止「同 cursor 的并发请求」,不阻塞 loadMore 从已有 buffer 切片。
  bool _fetching = false;
  // 翻页失败保留游标与已载内容，供列表显示显式重试入口。
  Object? _loadMoreError;
  AiNewsCategory? _category;
  // 代际令牌:每次 build 自增,用于让未完成的旧请求在 resolve 后识别「我已被新分类覆盖」。
  int _generation = 0;

  bool _forceNextBuild = false;
  Future<List<AiNewsItem>>? _pendingLoad;
  Future<void>? _refreshTask;

  @override
  Future<List<AiNewsItem>> build() {
    final force = _forceNextBuild;
    _forceNextBuild = false;
    return _pendingLoad = _load(force: force);
  }

  /* 重建当前查询并等待重新验证完成,即使缓存行已先行渲染。 */
  Future<void> refresh() => _refreshTask ??= _refreshHead().whenComplete(() => _refreshTask = null);

  Future<void> _refreshHead() async {
    _forceNextBuild = true;
    ref.invalidateSelf();
    await future;
    await _pendingLoad;
  }

  Future<List<AiNewsItem>> _load({required bool force}) async {
    _generation++;
    final gen = _generation;
    _category = ref.watch(aiNewsCategoryFilterProvider);
    _buffer = const [];
    _nextCursor = null;
    _hasApiMore = true;
    _fetching = false;
    _loadMoreError = null;

    final dao = ref.read(aiNewsCacheDaoProvider);
    final now = ref.read(clockProvider)();
    final freshness = ref.read(aiNewsFreshnessProvider.notifier);

    // Phase A:优先读缓存,瞬间出列表
    final cached = await dao.readAll(category: _category);
    final lastValidated = await dao.lastValidatedAt(category: _category);
    final fresh = await dao.isFresh(category: _category, cursor: null, ttl: CacheTtlConfig.aiNews, now: now);
    if (!ref.mounted || gen != _generation) {
      return const [];
    }
    if (cached.isNotEmpty) {
      freshness.state = fresh ? DataFreshness.freshCache : DataFreshness.staleCache;
      _buffer = cached;
      // 缓存里没有分页游标信息;乐观认为远端可能还有更多,
      // 让 loadMore 在 buffer 耗尽时尝试拉远端(走 head 刷新路径)
      _hasApiMore = true;
      state = AsyncData(_currentSlice());
    }

    // Phase B:缓存仍新鲜就不发请求,否则后台静默刷新
    ref.read(aiNewsLastValidatedAtProvider.notifier).state = lastValidated;
    if (!ref.mounted || gen != _generation) {
      return const [];
    }
    if (fresh && !force) {
      // 缓存命中且未过期:无需远端
      freshness.state = DataFreshness.freshCache;
      return _currentSlice();
    }

    await _fetchNextPage(generation: gen, force: force);
    if (!ref.mounted || gen != _generation) {
      return const [];
    }
    return _currentSlice();
  }

  /*
  *触底加载:优先从已缓冲数据切片;缓冲区不足且未在请求中时,再请求下一页。
  *
  *设计要点:不依赖 build() 是否完成,只要 buffer 里有数据就能增量展示;
  *  当需要请求新 cursor 页时,通过 [Future] 同步步队,避免与 build 阶段的
  *  初次请求或后续预取请求打架。
  */
  Future<void> loadMore() async {
    if (state.hasError || !hasMore) {
      return;
    }
    final shown = state.value?.length ?? 0;
    if (shown < _buffer.length) {
      final nextEnd = (shown + aiNewsPageSize).clamp(0, _buffer.length);
      if (nextEnd > shown) {
        state = AsyncData(_buffer.sublist(0, nextEnd));
      }
      return;
    }
    if (_fetching) {
      return;
    }
    final generation = _generation;
    _loadMoreError = null;
    state = AsyncData(List<AiNewsItem>.of(state.value ?? const []));
    while (_hasApiMore && (state.value?.length ?? 0) >= _buffer.length) {
      final previousCursor = _nextCursor;
      final previousBufferLength = _buffer.length;
      final succeeded = await _fetchNextPage(generation: generation, paging: true);
      if (!ref.mounted || generation != _generation) {
        return;
      }
      if (!succeeded) {
        break;
      }
      if (_buffer.length > previousBufferLength || !_hasApiMore) {
        break;
      }
      if (_nextCursor == previousCursor) {
        _hasApiMore = false;
        break;
      }
    }
    final newShown = state.value?.length ?? 0;
    final nextEnd = (newShown + aiNewsPageSize).clamp(0, _buffer.length);
    if (nextEnd > newShown) {
      state = AsyncData(_buffer.sublist(0, nextEnd));
    } else if (!_hasApiMore) {
      state = AsyncData(List<AiNewsItem>.of(state.value ?? const []));
    }
  }

  /*
  *是否还有更多条目可加载(供 UI 决定是否显示底部 loader / 「没有更多」)。
  */
  bool get hasMore {
    final shown = state.value?.length ?? 0;
    return shown < _buffer.length || _hasApiMore;
  }

  /* 当前翻页错误；重试或切换查询后清除。 */
  Object? get loadMoreError => _loadMoreError;

  List<AiNewsItem> _currentSlice() => _buffer.sublist(0, _buffer.length.clamp(0, aiNewsPageSize));

  /* 返回请求是否成功，避免把失败后保留的游标误判为分页结束。 */
  Future<bool> _fetchNextPage({int? generation, bool force = false, bool paging = false}) async {
    final gen = generation ?? _generation;
    if (!ref.mounted || gen != _generation || _fetching) {
      return false;
    }
    _fetching = true;
    final freshness = ref.read(aiNewsFreshnessProvider.notifier);
    // 关键不变量:cursor=null 表示「拉 head 页」(初始化或刷新),
    // 用新结果覆盖 buffer;cursor 非空表示「翻下一页」,追加到 buffer。
    final requestCursor = _nextCursor;
    final requestCategory = _category;
    final isHead = requestCursor == null;
    try {
      final result = await ref.read(aiNewsRepositoryProvider).fetchItems(category: requestCategory, cursor: requestCursor, force: force);
      final digest = result.data;
      if (!ref.mounted || gen != _generation) {
        return false;
      }
      // Cache reads carry their original validation time, never the current time.
      final dao = ref.read(aiNewsCacheDaoProvider);
      final now = ref.read(clockProvider)();
      final validatedAt = result.validatedAt ?? (result.freshness == DataFreshness.live ? now : null);
      final validated = validatedAt != null && (result.freshness == DataFreshness.live || result.freshness == DataFreshness.freshCache);
      await dao.upsertPage(
        category: requestCategory,
        // 分页按实际 cursor 落盘；新鲜度判断仍只读取 head 的 meta。
        cursor: requestCursor,
        digest: digest,
        now: validatedAt ?? now,
        validated: validated,
      );
      if (!ref.mounted || gen != _generation) {
        return false;
      }
      // 缓存保存完成后才推进游标，写入失败仍能重试原页。
      _buffer = _mergeUnique(isHead ? [...digest.items, ..._buffer] : [..._buffer, ...digest.items]);
      final nextCursor = digest.nextCursor?.trim();
      _nextCursor = nextCursor == null || nextCursor.isEmpty ? null : nextCursor;
      _hasApiMore = digest.hasNext && _nextCursor != null;
      // A successful later page cannot erase a stale head query's warning.
      if (isHead || result.freshness == DataFreshness.staleCache) freshness.state = result.freshness;
      if (isHead && validated) ref.read(aiNewsLastValidatedAtProvider.notifier).state = validatedAt;
      // 翻页拿到的是陈旧缓存(本次回源失败):内容照常并入、游标照常推进,但不算成功,
      // 触底循环不再顺着过期游标连续请求下一页。
      return !(paging && (result.freshness == DataFreshness.staleCache || result.freshness == DataFreshness.seed));
    } catch (e) {
      if (!ref.mounted || gen != _generation) {
        return false;
      }
      try {
        await ref.read(aiNewsCacheDaoProvider).markValidationFailed(category: requestCategory, cursor: requestCursor);
      } catch (error) {
        AppLogger.warn('aiNewsPageValidationStatus', meta: {'error': error.runtimeType.toString()});
      }
      if (!ref.mounted || gen != _generation) return false;
      // 后台刷新失败容忍:已有缓存数据就不报错,标记为陈旧缓存兜底
      if (_buffer.isNotEmpty) {
        freshness.state = DataFreshness.staleCache;
        if (paging) {
          _loadMoreError = e;
          state = AsyncData(List<AiNewsItem>.of(state.value ?? const []));
        }
        return false;
      }
      // 没有任何缓存且远端不可用:回退到本地种子数据,保证首启可渲染。
      _buffer = AiNewsSeedData.items.where((item) => _category == null || item.category == _category).toList(growable: false);
      _hasApiMore = false;
      freshness.state = DataFreshness.seed;
      state = AsyncData(_currentSlice());
      return false;
    } finally {
      if (gen == _generation) {
        _fetching = false;
      }
    }
  }

  List<AiNewsItem> _mergeUnique(List<AiNewsItem> items) {
    final seen = <String>{};
    return [
      for (final item in items)
        if (seen.add(item.id)) item,
    ];
  }
}
