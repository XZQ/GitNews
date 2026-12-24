import 'dart:io';

import 'package:win32/win32.dart';

import '../utils/app_logger.dart';

// 注册这些 scheme 会劫持用户机器上的系统协议处理,只接受自定义 scheme。
const Set<String> _reservedSchemes = {'http', 'https', 'file', 'ftp', 'mailto', 'ws', 'wss'};

/*
*为 OAuth 回调注册 Windows 自定义 URL 协议。
*
*app_links 只从命令行读取深链,不代为注册协议;当前以未打包目录分发,也没有
*安装器写注册表。发起第三方登录前按 AUTH_REDIRECT_URL 的 scheme 写入
*HKCU\Software\Classes\<scheme>,让浏览器能把授权结果送回本应用。
*全部尽力而为:失败只留诊断线索,不阻断登录流程。
*/
void registerOAuthCallbackProtocol(String redirectUrl) {
  if (!Platform.isWindows) {
    return;
  }
  final scheme = Uri.tryParse(redirectUrl)?.scheme ?? '';
  if (scheme.isEmpty || _reservedSchemes.contains(scheme)) {
    return;
  }
  final base = 'Software\\Classes\\$scheme';
  final command = '"${Platform.resolvedExecutable}" "%1"';
  final entries = <(String, String, String)>[(base, '', 'URL:$scheme'), (base, 'URL Protocol', ''), ('$base\\shell\\open\\command', '', command)];
  final failures = <String>[];
  try {
    for (final (subKey, valueName, data) in entries) {
      final code = _writeString(subKey, valueName, data);
      if (code != NO_ERROR) {
        failures.add('$subKey|$valueName=$code');
      }
    }
  } catch (error) {
    AppLogger.warn('oauthProtocol.registerFailed', meta: {'scheme': scheme, 'error': error.runtimeType.toString()});
    return;
  }
  if (failures.isNotEmpty) {
    AppLogger.warn('oauthProtocol.registerFailed', meta: {'scheme': scheme, 'failures': failures});
  }
}

/* 写入一个 REG_SZ 值(键不存在时由 RegSetKeyValue 一并创建)。 */
int _writeString(String subKey, String valueName, String data) {
  final subKeyPtr = subKey.toPcwstr();
  final valueNamePtr = valueName.toPcwstr();
  final dataPtr = data.toPcwstr();
  try {
    // cbData 含结尾 NUL;Dart 字符串长度即 UTF-16 码元数。
    return RegSetKeyValue(HKEY_CURRENT_USER, subKeyPtr, valueNamePtr, REG_SZ, dataPtr, (data.length + 1) * 2);
  } finally {
    free(subKeyPtr);
    free(valueNamePtr);
    free(dataPtr);
  }
}
