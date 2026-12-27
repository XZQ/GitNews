import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_endpoints_config.dart';
import '../di/providers.dart';
import '../errors/app_exception.dart';
import '../network/dio_client.dart';
import '../preferences/github_token_controller.dart';
import '../shared/local_content_controller.dart';
import 'github_api_support.dart';

/*
 *GitHub Device Flow 登录状态机。
 */
enum DeviceFlowStatus { idle, awaiting, polling, success, error, expired, denied }

class DeviceFlowState {
  const DeviceFlowState({this.status = DeviceFlowStatus.idle, this.userCode, this.verificationUri, this.verificationUriComplete, this.interval = 5, this.expiresIn = 900, this.error});

  final DeviceFlowStatus status;
  final String? userCode;
  final String? verificationUri;
  final String? verificationUriComplete;
  final int interval;
  final int expiresIn;
  final String? error;

  DeviceFlowState copyWith({DeviceFlowStatus? status, String? userCode, String? verificationUri, String? verificationUriComplete, int? interval, int? expiresIn, String? error}) => DeviceFlowState(
    status: status ?? this.status,
    userCode: userCode ?? this.userCode,
    verificationUri: verificationUri ?? this.verificationUri,
    verificationUriComplete: verificationUriComplete ?? this.verificationUriComplete,
    interval: interval ?? this.interval,
    expiresIn: expiresIn ?? this.expiresIn,
    error: error ?? this.error,
  );
}

/*
 *GitHub Device Flow OAuth 控制器。
 *
 *桌面端无回调 URL,采用 Device Flow:
 *1. [start] 向 `/login/device/code` 申请 `device_code` + `user_code`;
 *2. 自动打开浏览器到授权页,用户粘贴 `user_code` 完成授权;
 *3. 后台轮询 `/login/oauth/access_token`,拿到 `access_token` 后写入
 *   [githubTokenControllerProvider](安全存储)并拉取真实用户信息回填
 *   [localContentControllerProvider]。
 */
class GithubDeviceFlowController extends Notifier<DeviceFlowState> {
  static const String _scope = 'read:user';

  // 轮询间隔的安全区间:间隔为 0 会变成热循环,过大则登录迟迟没有结果。
  static const int _minPollIntervalSeconds = 1;
  static const int _maxPollIntervalSeconds = 300;

  Timer? _timer;
  String? _deviceCode;
  // 代际令牌:每次 start / cancel 自增。迟到的旧请求(用户已重试或取消)据此
  // 识别自己已被取代,不再打开浏览器、也不再开始轮询。
  int _generation = 0;

  @override
  DeviceFlowState build() {
    ref.onDispose(() => _timer?.cancel());
    return const DeviceFlowState();
  }

  Dio get _dio => ref.read(githubDeviceFlowDioProvider);

  Future<void> start() async {
    // 重新开始登录时先停掉上一轮轮询,避免两个定时器同时请求。
    final generation = ++_generation;
    _timer?.cancel();
    _deviceCode = null;
    if (!ApiEndpointsConfig.githubOAuthConfigured) {
      state = const DeviceFlowState(status: DeviceFlowStatus.error, error: 'not_configured');
      return;
    }
    state = const DeviceFlowState(status: DeviceFlowStatus.awaiting);
    try {
      final resp = await _dio.post<Map<String, Object?>>(
        ApiEndpointsConfig.githubDeviceCodePath,
        data: {'client_id': ApiEndpointsConfig.githubOAuthClientId, 'scope': _scope},
        options: Options(contentType: Headers.formUrlEncodedContentType, headers: {'Accept': 'application/json'}),
      );
      if (generation != _generation) {
        // 等待期间已被新一轮 start 或 cancel 取代,这一份设备码作废。
        return;
      }
      final data = resp.data;
      if (data == null) {
        throw const AppException(kind: AppExceptionKind.parse);
      }
      _deviceCode = GitHubJson.string(data['device_code']);
      state = DeviceFlowState(
        status: DeviceFlowStatus.awaiting,
        userCode: GitHubJson.string(data['user_code']),
        verificationUri: GitHubJson.string(data['verification_uri']),
        verificationUriComplete: GitHubJson.nullableString(data['verification_uri_complete']),
        interval: GitHubJson.intValue(data['interval']).clamp(_minPollIntervalSeconds, _maxPollIntervalSeconds),
        expiresIn: GitHubJson.intValue(data['expires_in']),
      );
      final uri = state.verificationUriComplete ?? state.verificationUri;
      if (uri != null) {
        await launchUrl(Uri.parse(uri), mode: LaunchMode.externalApplication);
      }
      if (generation != _generation || !ref.mounted) {
        return;
      }
      _beginPolling(generation);
    } on DioException catch (e) {
      if (generation != _generation) {
        return;
      }
      state = DeviceFlowState(status: DeviceFlowStatus.error, error: e.message ?? 'network');
    } on AppException catch (e) {
      if (generation != _generation) {
        return;
      }
      state = DeviceFlowState(status: DeviceFlowStatus.error, error: e.kind.name);
    } catch (e) {
      if (generation != _generation) {
        return;
      }
      state = DeviceFlowState(status: DeviceFlowStatus.error, error: e.toString());
    }
  }

  void _beginPolling(int generation) {
    _timer?.cancel();
    state = state.copyWith(status: DeviceFlowStatus.polling);
    _timer = Timer.periodic(Duration(seconds: state.interval), (_) => _tick(generation));
  }

  Future<void> _tick(int generation) async {
    final deviceCode = _deviceCode;
    if (deviceCode == null || generation != _generation) {
      return;
    }
    try {
      final resp = await _dio.post<Map<String, Object?>>(
        ApiEndpointsConfig.githubDeviceTokenPath,
        data: {'client_id': ApiEndpointsConfig.githubOAuthClientId, 'device_code': deviceCode, 'grant_type': 'urn:ietf:params:oauth:grant-type:device_code'},
        options: Options(contentType: Headers.formUrlEncodedContentType, headers: {'Accept': 'application/json'}),
      );
      if (generation != _generation) {
        return;
      }
      final data = resp.data;
      if (data == null) {
        return;
      }
      if (data['error'] != null) {
        final err = GitHubJson.string(data['error']);
        if (err == 'authorization_pending') {
          return;
        }
        if (err == 'slow_down') {
          state = state.copyWith(interval: (state.interval + 5).clamp(_minPollIntervalSeconds, _maxPollIntervalSeconds));
          _beginPolling(generation);
          return;
        }
        _timer?.cancel();
        state = DeviceFlowState(status: err == 'access_denied' ? DeviceFlowStatus.denied : DeviceFlowStatus.expired);
        return;
      }
      final token = GitHubJson.string(data['access_token']);
      if (token.isEmpty) {
        return;
      }
      _timer?.cancel();
      await _complete(token, generation);
    } on DioException {
      // 轮询期间网络抖动:保持等待,下次继续。
    }
  }

  Future<void> _complete(String token, int generation) async {
    await ref.read(githubTokenControllerProvider.notifier).setToken(token);
    if (generation != _generation || !ref.mounted) {
      return;
    }
    try {
      final user = await ref
          .read(dioProvider)
          .get<Map<String, Object?>>(
            ApiEndpointsConfig.githubUserPath,
            options: Options(headers: GitHubApiSupport.headers(token: token)),
          );
      final login = GitHubJson.nullableString(user.data?['login']);
      final avatar = GitHubJson.nullableString(user.data?['avatar_url']);
      if (login != null) {
        await ref.read(localContentControllerProvider.notifier).setCachedUser(name: login, avatarUrl: avatar);
      }
    } catch (_) {
      // 即便拉不到用户信息,Token 已写入,不影响后续 API 调用。
    }
    if (generation != _generation || !ref.mounted) {
      return;
    }
    state = const DeviceFlowState(status: DeviceFlowStatus.success);
  }

  /* 仍在等待授权时取消;已有结果(成功 / 失败 / 过期)的流程保持不动。供离开登录页时调用。 */
  void cancelIfWaiting() {
    if (state.status == DeviceFlowStatus.awaiting || state.status == DeviceFlowStatus.polling) {
      cancel();
    }
  }

  void cancel() {
    _generation++;
    _timer?.cancel();
    _deviceCode = null;
    state = const DeviceFlowState();
  }
}

final githubDeviceFlowProvider = NotifierProvider<GithubDeviceFlowController, DeviceFlowState>(GithubDeviceFlowController.new);

final githubDeviceFlowDioProvider = Provider<Dio>((ref) => DioClient.create(baseUrl: ApiEndpointsConfig.githubWebBaseUrl));
