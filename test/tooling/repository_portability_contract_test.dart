import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('repository portability check stays ASCII-only and names sync conflict copies', () {
    final script = File('tools/check_repository_portability.ps1').readAsStringSync();

    expect(script.codeUnits.every((unit) => unit < 0x80), isTrue, reason: 'Windows PowerShell 5.1 无 BOM 时按系统 ANSI 读取脚本，非 ASCII 字符会损坏解析');
    expect(script, contains(r'_\u51b2\u7a81\u6587\u4ef6_'), reason: '同步盘冲突副本标记必须以码点形式写成 ASCII 正则');
    expect(script, contains('sync conflict copy'));
    expect(script, contains("(\$errors -join \"`n\")"), reason: 'ErrorActionPreference=Stop 会让第一条 Write-Error 终止脚本，必须合并成一条记录才能报出全部发现');
  });
}
