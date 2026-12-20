import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/github/github_device_flow_controller.dart';
import 'package:github_news/features/profile/presentation/widgets/device_flow_content.dart';

/*
*设备码只对当前登录页有意义:离开页面时,仍在等待授权的流程必须被取消,
*已有结果(成功 / 失败 / 过期)的流程保持不动。
*/
class _FlowFrom extends GithubDeviceFlowController {
  _FlowFrom(this.initial);

  final DeviceFlowState initial;

  @override
  DeviceFlowState build() {
    // 保留基类注册的 dispose 清理。
    super.build();
    return initial;
  }
}

class _AwaitingFlow extends _FlowFrom {
  _AwaitingFlow() : super(const DeviceFlowState(status: DeviceFlowStatus.awaiting, userCode: 'ABCD-1234'));
}

class _SucceededFlow extends _FlowFrom {
  _SucceededFlow() : super(const DeviceFlowState(status: DeviceFlowStatus.success));
}

const _gone = MaterialApp(home: Scaffold(body: SizedBox()));

void main() {
  testWidgets('leaving the page cancels a flow that is still waiting for authorization', (tester) async {
    final container = ProviderContainer(overrides: [githubDeviceFlowProvider.overrideWith(_AwaitingFlow.new)]);
    addTearDown(container.dispose);
    expect(container.read(githubDeviceFlowProvider).status, DeviceFlowStatus.awaiting);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: DeviceFlowContent(state: DeviceFlowState(status: DeviceFlowStatus.awaiting)),
          ),
        ),
      ),
    );
    await tester.pumpWidget(_gone);

    expect(container.read(githubDeviceFlowProvider).status, DeviceFlowStatus.idle);
  });

  testWidgets('a finished flow keeps its result when the page goes away', (tester) async {
    final container = ProviderContainer(overrides: [githubDeviceFlowProvider.overrideWith(_SucceededFlow.new)]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: DeviceFlowContent(state: DeviceFlowState(status: DeviceFlowStatus.success)),
          ),
        ),
      ),
    );
    await tester.pumpWidget(_gone);

    expect(container.read(githubDeviceFlowProvider).status, DeviceFlowStatus.success);
  });
}
