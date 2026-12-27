import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../utils/app_logger.dart';

/*
*桌面生命周期:关闭窗口时隐藏到托盘，托盘可恢复或彻底退出。
*所有插件调用均为最佳努力，初始化失败不会阻断主应用启动。
*/
class DesktopIntegrationService with WindowListener, TrayListener {
  DesktopIntegrationService._();

  /* 创建独立生命周期实例，测试不会污染生产单例。 */
  @visibleForTesting
  DesktopIntegrationService.forTesting();

  static final instance = DesktopIntegrationService._();

  bool _initialized = false;
  bool _quitting = false;
  bool _notificationsReady = false;

  // 只有窗口插件和完整托盘入口都可用时，关闭才可以隐藏窗口。
  bool _hideOnClose = false;
  final List<LocalNotification> _activeNotifications = [];

  bool get supported => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  bool get active => supported && _hideOnClose;

  /* 先建立可恢复的托盘入口，再接管窗口关闭；失败时保留默认关闭。 */
  Future<void> initialize() async {
    if (!supported || _initialized) {
      return;
    }
    _initialized = true;
    var windowReady = false;
    try {
      await windowManager.ensureInitialized();
      windowReady = true;
      unawaited(_showInitialWindow());
    } catch (_) {
      // 窗口插件不可用时保留系统默认关闭行为。
    }
    try {
      final iconPath = _trayIconPath();
      if (iconPath == null) {
        throw StateError('No tray icon available for current platform');
      }
      await trayManager.setIcon(iconPath);
      await trayManager.setToolTip(_appName());
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show_window', label: _label(show: true)),
            MenuItem.separator(),
            MenuItem(key: 'exit_app', label: _label(show: false)),
          ],
        ),
      );
      trayManager.addListener(this);
      if (windowReady) {
        await windowManager.setPreventClose(true);
        windowManager.addListener(this);
        _hideOnClose = true;
      }
    } catch (_) {
      _hideOnClose = false;
      windowManager.removeListener(this);
      trayManager.removeListener(this);
      try {
        await trayManager.destroy();
      } catch (_) {
        // 尽力移除不完整的托盘入口。
      }
      if (windowReady) {
        try {
          await windowManager.setPreventClose(false);
        } catch (_) {
          // 没有注册关闭监听，不会主动隐藏仍可见的窗口。
        }
      }
    }
    try {
      await localNotifier.setup(appName: _appName(), shortcutPolicy: ShortcutPolicy.requireCreate);
      _notificationsReady = true;
    } catch (_) {
      _notificationsReady = false;
    }
  }

  /* 保持首帧前的非阻塞窗口展示，并在插件异步失败时保留可见窗口。 */
  Future<void> _showInitialWindow() async {
    try {
      await windowManager.waitUntilReadyToShow(WindowOptions(title: _appName(), titleBarStyle: TitleBarStyle.hidden, windowButtonVisibility: false), () {
        unawaited(showWindow());
      });
    } catch (_) {
      // Flutter Runner 仍负责首帧窗口展示。
    }
  }

  Future<void> showWindow() async {
    if (!supported) {
      return;
    }
    try {
      await windowManager.show();
      await windowManager.focus();
      await windowManager.setSkipTaskbar(false);
    } catch (_) {
      AppLogger.warn('desktop.showWindowFailed', meta: {'op': 'show'});
    }
  }

  Future<void> showNotification({required String title, required String body}) async {
    if (!_notificationsReady) {
      return;
    }
    try {
      final notification = LocalNotification(title: title, body: body)..onClick = showWindow;
      _activeNotifications.add(notification);
      if (_activeNotifications.length > 20) {
        final oldest = _activeNotifications.removeAt(0);
        // 回收旧通知失败不能连带拦下新通知的展示。
        try {
          await oldest.destroy();
        } catch (_) {
          AppLogger.warn('desktop.notificationDestroyFailed', meta: {'op': 'destroy'});
        }
      }
      await notification.show();
    } catch (_) {
      // 系统通知失败不影响应用内提醒落库。
      AppLogger.warn('desktop.notificationFailed', meta: {'op': 'show'});
    }
  }

  @override
  void onWindowClose() {
    if (_quitting || !_hideOnClose) {
      return;
    }
    unawaited(
      windowManager.hide().catchError((Object _) {
        AppLogger.warn('desktop.hideFailed', meta: {'op': 'hide'});
      }),
    );
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(showWindow());
  }

  @override
  void onTrayIconRightMouseUp() {
    unawaited(
      trayManager.popUpContextMenu().catchError((Object _) {
        AppLogger.warn('desktop.trayMenuFailed', meta: {'op': 'contextMenu'});
      }),
    );
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show_window':
        unawaited(showWindow());
      case 'exit_app':
        unawaited(_quit());
    }
  }

  Future<void> _quit() async {
    _quitting = true;
    try {
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
      await windowManager.destroy();
    } catch (_) {
      AppLogger.warn('desktop.quitFailed', meta: {'op': 'destroy'});
      exit(0);
    }
  }

  /* 解析当前平台可用的托盘图标路径;当前仅 Windows 打包了 .ico 资产。 */
  String? _trayIconPath() {
    if (!Platform.isWindows) {
      return null;
    }
    final relative = p.join('windows', 'runner', 'resources', 'app_icon.ico');
    final bundled = p.join(File(Platform.resolvedExecutable).parent.path, 'data', 'flutter_assets', relative);
    return File(bundled).existsSync() ? bundled : p.join(Directory.current.path, relative);
  }

  bool get _isChineseLocale => Platform.localeName.toLowerCase().startsWith('zh');

  String _appName() => _isChineseLocale ? 'AI资讯' : 'AI News';

  String _label({required bool show}) {
    if (show) {
      return _isChineseLocale ? '打开 AI资讯' : 'Open AI News';
    }
    return _isChineseLocale ? '退出' : 'Quit';
  }
}
