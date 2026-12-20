/*
*AI HOT 低流量轮询指纹。
*值为不透明字符串,只用于对比是否变化。
*/
class AiHotFingerprint {
  const AiHotFingerprint({required this.selected});

  // 精选流头部指纹。
  final String selected;
}

/*
*AI HOT API 与 Skill 版本信息。
*/
class AiHotVersion {
  const AiHotVersion({required this.apiVersion});

  // REST API 合同版本;其余版本字段从未展示,不再解码。
  final String apiVersion;
}
