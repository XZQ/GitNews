import '../../../core/domain/data_freshness.dart';
import '../domain/trending_repository.dart';

/* 
*趋势数据源抽象。
*/
abstract interface class TrendingDataSource {
  Future<TrendingDigest> fetchTrending(TrendingQuery query, {bool force = false});
}

abstract interface class FreshnessTrendingDataSource {
  Future<DataResult<TrendingDigest>> fetchTrendingResult(TrendingQuery query, {bool force = false});
}
