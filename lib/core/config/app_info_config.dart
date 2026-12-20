/*
*应用版本与对外标识信息。
*
*与 pubspec.yaml 的 `version: X.Y.Z+N` 保持一致,由
*test/core/config/app_info_config_test.dart 对照 pubspec.yaml 机械校验;
*升级版本时只需同步修改本文件与 pubspec.yaml。
*/
class AppInfoConfig {
  const AppInfoConfig._();

  // 版本名,对应 pubspec.yaml 中 `+` 之前的部分。
  static const String versionName = '1.6.0';

  // 构建号,对应 pubspec.yaml 中 `+` 之后的部分。
  static const String buildNumber = '6';

  // 主次版本,用于对外标识。
  static const String majorMinor = '1.6';

  // 项目主页("关于"卡片展示;此前为不存在的占位域名 github-news.app)。
  static const String projectUrl = 'https://github.com/XZQ/GitNews';

  // 远端请求共用的 User-Agent:标识产品、版本与联系地址。
  static const String userAgent = 'GitNews/$majorMinor (+https://github.com/XZQ/GitNews)';
}
