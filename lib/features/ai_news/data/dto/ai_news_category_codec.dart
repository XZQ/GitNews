import '../../../../core/utils/app_logger.dart';
import '../../domain/ai_news_item.dart';

/*
*AI 资讯分类编码解码。
*服务端响应或本地行里出现未知编码时回退为「行业」并告警;同一编码在进程内
*只告警一次,避免整页同类条目逐条刷日志。告警 meta 只带编码,不带条目内容。
*/
class AiNewsCategoryCodec {
  const AiNewsCategoryCodec._();

  // 已告警过的未知分类编码(进程内去重)。
  static final Set<String> _warnedCodes = <String>{};

  // 写入日志的编码长度上限;超长值视为脏数据,只记录长度。
  static const int _maxLoggedCodeLength = 32;

  /* 解析分类编码;未知编码回退 [AiNewsCategory.industry] 并记录一次告警。 */
  static AiNewsCategory decode(String? code, {required String op}) {
    final direct = AiNewsCategory.fromCode(code);
    if (direct != null) {
      return direct;
    }
    final raw = (code ?? '').trim();
    if (_warnedCodes.add(raw)) {
      AppLogger.warn('aiNews.unknownCategory', meta: {'op': op, 'category': raw.length <= _maxLoggedCodeLength ? raw : 'oversize:${raw.length}'});
    }
    return AiNewsCategory.industry;
  }
}
