import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/config/api_endpoints_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/ai_enrichment_api_support.dart';
import '../domain/ai_news_item.dart';

/*
*调用发布方的受限资讯增强接口，不接受任意提示词或模型密钥。
*/
class AiDigestLlmClient {
  const AiDigestLlmClient(this._dio, {required this.serviceUrl});

  // 不配置自动重试，避免重复计费。
  final Dio _dio;

  // 公开服务地址。
  final String serviceUrl;

  // 对齐服务端 AiEnrichmentInput 字段长度上限,避免长条目触发 422。
  static const int _maxTitleLength = 512;
  static const int _maxSummaryLength = 8000;
  static const int _maxSourceLength = 128;
  static const int _maxUrlLength = 2048;

  /* 只提交文章字段与用户会话，禁止重定向携带认证头。 */
  Future<String> enrich({required String accessToken, required AiNewsItem item}) async {
    if (!AiEnrichmentApiSupport.isAllowedServiceUrl(serviceUrl) || accessToken.trim().isEmpty) {
      throw const AppException(kind: AppExceptionKind.unauthorized);
    }
    try {
      final response = await _dio.post<Map<String, Object?>>(
        Uri.parse(serviceUrl.trim()).resolve(ApiEndpointsConfig.aiEnrichmentPath).toString(),
        data: {
          'title': _bound(item.title, _maxTitleLength),
          'title_en': _bound(item.titleEn, _maxTitleLength),
          'summary': _bound(item.summary, _maxSummaryLength),
          'source': _bound(item.source, _maxSourceLength),
          'url': _bound(item.url, _maxUrlLength),
        },
        options: Options(headers: AiEnrichmentApiSupport.headers(accessToken), followRedirects: false, maxRedirects: 0),
      );
      final data = response.data;
      if (data == null || data['model'] != ApiEndpointsConfig.aiDigestDefaultModel || data['enrichment'] is! Map) {
        throw const AppException(kind: AppExceptionKind.parse);
      }
      return jsonEncode(data['enrichment']);
    } on DioException catch (error) {
      // 不保留携带用户认证头的原始网络异常。
      throw AppException(kind: error.toAppException().kind);
    }
  }

  /* 按码元上限截断且不拆开 UTF-16 代理对。 */
  static String _bound(String value, int maxLength) {
    final trimmed = value.trim();
    if (trimmed.length <= maxLength) {
      return trimmed;
    }
    var end = maxLength;
    if (end > 0) {
      final unit = trimmed.codeUnitAt(end - 1);
      if (unit >= 0xd800 && unit <= 0xdbff) {
        end--;
      }
    }
    return trimmed.substring(0, end);
  }
}
