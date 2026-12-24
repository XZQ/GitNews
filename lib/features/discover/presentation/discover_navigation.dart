import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../domain/discover_entities.dart';

/*
*发现页详情跳转目标。
*
*白名单人物同样落到其代表仓库的详情路由;参数交给 go_router 统一编码,
*不再手写 `Uri.encodeComponent` 路径字符串。
*/
({String routeName, Map<String, String> pathParameters}) discoverProfileDetailTarget(DiscoverProfileEntity profile) =>
    (routeName: 'discover_detail', pathParameters: {'fullName': profile.featuredRepoFullName});

void goDiscoverRepoDetail(BuildContext context, String fullName) => context.goNamed('discover_detail', pathParameters: {'fullName': fullName});

void goDiscoverProfileDetail(BuildContext context, DiscoverProfileEntity profile) {
  final target = discoverProfileDetailTarget(profile);
  context.goNamed(target.routeName, pathParameters: target.pathParameters);
}
