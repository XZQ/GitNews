import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/i18n/app_localizations.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/empty_view.dart';
import '../../../shared/widgets/error_view.dart';

class WebViewPage extends StatefulWidget {
  const WebViewPage({required this.url, this.title, this.showPageActions = true, super.key});

  final String url;
  final String? title;

  // 是否显示刷新、外部打开与复制链接等通用页面动作。
  final bool showPageActions;

  @override
  State<WebViewPage> createState() => _WebViewPageState();
}

class _WebViewPageState extends State<WebViewPage> {
  InAppWebViewController? _controller;
  String _pageTitle = '';
  int _progress = 0;
  bool _canGoBack = false;
  bool _failed = false;
  bool _hasLoadedAnyContent = false;

  // 移动端页面更轻量,沿用移动版 UA;桌面端不覆盖,使用 WebView2 的桌面 UA,
  // 避免桌面应用里显示手机版网页。
  static String? get _userAgent {
    final mobile = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    return mobile ? _mobileUa : null;
  }

  static const String _mobileUa =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, '
      'like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  // 外跳只放行网页与常见联系协议,防止不可信页面借 window.open 唤起本机 file:// 等协议。
  static const Set<String> _allowedExternalSchemes = {'http', 'https', 'mailto', 'tel'};

  /* 把安全的外跳协议或新窗口请求交给系统浏览器;失败或不受支持时静默,不打断当前页面。 */
  static Future<void> _launchExternally(Uri? uri) async {
    if (uri == null || !_allowedExternalSchemes.contains(uri.scheme.toLowerCase())) {
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // 系统没有对应协议的处理程序时保持当前页面不变。
    }
  }

  /* 应用内只承接 http(s) 导航。 */
  static bool _isWebUri(Uri? uri) => uri != null && (uri.scheme == 'http' || uri.scheme == 'https');

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uri = Uri.tryParse(widget.url);
    final urlInvalid = widget.url.isEmpty || uri == null || !_isHttpScheme(uri);
    final title = widget.title?.isNotEmpty == true ? widget.title! : _pageTitle;
    return Scaffold(
      appBar: _WebViewAppBar(
        title: title,
        host: _hostFromUrl(widget.url),
        urlInvalid: urlInvalid,
        showPageActions: widget.showPageActions,
        onBack: _onBack,
        onRefresh: _retry,
        onOpenInBrowser: _openInBrowser,
        onCopyLink: _copyLink,
      ),
      body: urlInvalid ? EmptyView(icon: Icons.link_off_rounded, message: l10n.tr('webview.invalid')) : _WebViewBody(state: this),
    );
  }

  Future<void> _onBack() async {
    if (_canGoBack && _controller != null) {
      await _controller!.goBack();
      return;
    }
    if (!mounted) {
      return;
    }
    await Navigator.of(context).maybePop();
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null || !_isHttpScheme(uri)) {
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (!mounted) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.tr('webview.copied'))));
  }

  void _retry() {
    setState(() {
      _failed = false;
      _hasLoadedAnyContent = false;
      _progress = 0;
    });
    _controller?.reload();
  }

  void onTitleChanged(String? t) {
    if (!mounted) {
      return;
    }
    setState(() => _pageTitle = t ?? '');
  }

  void onProgressChanged(int progress) {
    if (!mounted) {
      return;
    }
    setState(() {
      _progress = progress;
      if (progress > 0 && progress < 100) {
        _failed = false;
      }
      if (progress > 30) {
        _hasLoadedAnyContent = true;
      }
    });
  }

  void onLoadStopFinished(bool canBack) {
    if (!mounted) {
      return;
    }
    setState(() {
      _canGoBack = canBack;
      _failed = false;
      _hasLoadedAnyContent = true;
    });
  }

  void onMainFrameError() {
    if (!mounted) {
      return;
    }
    if (_hasLoadedAnyContent) {
      return;
    }
    setState(() => _failed = true);
  }

  static String _hostFromUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri?.host.isNotEmpty == true ? uri!.host : (uri?.authority ?? url);
  }

  static bool _isHttpScheme(Uri uri) => uri.scheme == 'http' || uri.scheme == 'https';
}

class _WebViewAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _WebViewAppBar({
    required this.title,
    required this.host,
    required this.urlInvalid,
    required this.showPageActions,
    required this.onBack,
    required this.onRefresh,
    required this.onOpenInBrowser,
    required this.onCopyLink,
  });

  final String title;
  final String host;
  final bool urlInvalid;
  final bool showPageActions;
  final Future<void> Function() onBack;
  final VoidCallback onRefresh;
  final Future<void> Function() onOpenInBrowser;
  final Future<void> Function() onCopyLink;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return AppBar(
      leading: BackButton(onPressed: onBack),
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title.isNotEmpty ? title : host, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.titleMedium),
          Text(
            host,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelSmall.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        if (showPageActions) ...[
          IconButton(tooltip: l10n.tr('webview.refresh'), icon: const Icon(Icons.refresh_rounded), onPressed: urlInvalid ? null : onRefresh),
          IconButton(tooltip: l10n.tr('webview.open_in_browser'), icon: const Icon(Icons.open_in_new_rounded), onPressed: onOpenInBrowser),
          PopupMenuButton<String>(
            tooltip: l10n.tr('webview.more'),
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              if (v == 'copy') {
                onCopyLink();
              }
            },
            itemBuilder: (_) => [PopupMenuItem(value: 'copy', child: Text(l10n.tr('webview.copy_link')))],
          ),
        ],
      ],
    );
  }
}

class _WebViewBody extends StatelessWidget {
  const _WebViewBody({required this.state});

  final _WebViewPageState state;

  @override
  Widget build(BuildContext context) {
    final widget = state.widget;
    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(widget.url)),
          initialSettings: InAppWebViewSettings(
            useShouldOverrideUrlLoading: true,
            mediaPlaybackRequiresUserGesture: true,
            allowsInlineMediaPlayback: true,
            iframeAllow: 'fullscreen',
            // target=_blank 链接通过 onCreateWindow 转交系统浏览器,而不是在应用内静默无响应。
            javaScriptCanOpenWindowsAutomatically: true,
            supportMultipleWindows: true,
            userAgent: _WebViewPageState._userAgent,
          ),
          onWebViewCreated: (controller) => state._controller = controller,
          onTitleChanged: (controller, t) => state.onTitleChanged(t),
          onProgressChanged: (_, progress) => state.onProgressChanged(progress),
          shouldOverrideUrlLoading: (controller, navigationAction) async {
            final uri = navigationAction.request.url;
            if (_WebViewPageState._isWebUri(uri)) {
              return NavigationActionPolicy.ALLOW;
            }
            // mailto:/tel:/intent: 等其它协议留在 WebView 里只会得到错误页,交给系统处理。
            await _WebViewPageState._launchExternally(uri);
            return NavigationActionPolicy.CANCEL;
          },
          onCreateWindow: (controller, createWindowAction) async {
            await _WebViewPageState._launchExternally(createWindowAction.request.url);
            return false;
          },
          onLoadStop: (controller, _) async {
            final canBack = await controller.canGoBack();
            state.onLoadStopFinished(canBack);
          },
          onReceivedError: (controller, request, error) {
            final isMainFrame = request.url.toString() == widget.url || request.isForMainFrame == true;
            if (!isMainFrame) {
              return;
            }
            state.onMainFrameError();
          },
        ),
        if (state._progress > 0 && state._progress < 100 && !state._failed)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(value: state._progress / 100, minHeight: 2, backgroundColor: Colors.transparent),
          ),
        if (state._failed)
          ErrorView(
            error: const AppException(kind: AppExceptionKind.network),
            onRetry: state._retry,
          ),
      ],
    );
  }
}
