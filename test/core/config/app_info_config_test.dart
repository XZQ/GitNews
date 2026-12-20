import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/config/app_info_config.dart';

/* 读取 pubspec.yaml 顶层的 version 字段。 */
String _pubspecVersion() {
  final line = File('pubspec.yaml').readAsLinesSync().firstWhere((value) => value.startsWith('version:'));
  return line.substring('version:'.length).trim();
}

void main() {
  test('AppInfoConfig 与 pubspec.yaml 的 version 保持一致', () {
    final version = _pubspecVersion();
    final parts = version.split('+');
    expect(parts, hasLength(2), reason: 'pubspec.yaml version 应为 X.Y.Z+N 形式');

    final name = parts[0].split('.');
    expect(AppInfoConfig.versionName, parts[0]);
    expect(AppInfoConfig.buildNumber, parts[1]);
    expect(AppInfoConfig.majorMinor, '${name[0]}.${name[1]}');
    expect(AppInfoConfig.userAgent, startsWith('GitNews/${AppInfoConfig.majorMinor} '));
  });
}
