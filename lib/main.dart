import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bootstrap.dart';
import 'core/platform/desktop_integration_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DesktopIntegrationService.instance.initialize();
  // 移动端沉浸式:内容延伸到状态栏/手势条下,系统栏透明。
  // 桌面端此调用是无害 no-op。
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  // 全局崩溃兜底:release 下不显示 Flutter 红屏,而是友好提示。
  ErrorWidget.builder = _CrashFallback.new;
  runApp(const BootstrapApp());
}

/*
*全局崩溃兜底页。
*
*[ErrorWidget.builder] 拿不到 Localizations 上下文,提示文案只能按系统语言
*二选一,与 LocaleController 首次启动跟随系统语言的规则一致;debug 下保留
*异常原文方便定位。
*/
class _CrashFallback extends StatelessWidget {
  const _CrashFallback(this.details);

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    final isChinese = WidgetsBinding.instance.platformDispatcher.locale.languageCode.toLowerCase() == 'zh';
    final message = kDebugMode ? details.exceptionAsString() : (isChinese ? '应用遇到意外错误,请重启。' : 'The app ran into an unexpected error. Please restart it.');
    return Material(
      color: Colors.black87,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_outlined, color: Colors.redAccent, size: 48),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
