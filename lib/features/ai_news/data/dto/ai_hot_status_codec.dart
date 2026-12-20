import '../../domain/ai_hot_status.dart';
import 'ai_hot_json.dart';

/*
*AI HOT 指纹与版本信息 JSON codec。
*/
class AiHotStatusCodec {
  const AiHotStatusCodec._();

  /* 解码低流量轮询指纹。 */
  static AiHotFingerprint fingerprint(Map<String, Object?> json) {
    return AiHotFingerprint(selected: AiHotJson.string(json['selected']));
  }

  /* 解码 API 合同版本。 */
  static AiHotVersion version(Map<String, Object?> json) {
    return AiHotVersion(apiVersion: AiHotJson.string(json['apiVersion']));
  }
}
