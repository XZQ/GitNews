import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/bootstrap.dart';
import 'package:github_news/core/auth/auth_models.dart';
import 'package:github_news/core/storage/cache_meta_dao.dart';
import 'package:github_news/core/storage/json_snapshot_cache_dao.dart';
import 'package:github_news/core/storage/local_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('startup probe never marks a recovery page as ready', (tester) async {
    final states = <String>[];
    await tester.pumpWidget(
      BootstrapApp(initializer: () async => BootstrapResult.failure(StateError('private detail'), StackTrace.empty), startupReporter: (status, {error}) async => states.add(status)),
    );
    await tester.pumpAndSettle();
    expect(states, ['initializing', 'failed']);
    expect(find.byIcon(Icons.restart_alt_rounded), findsOneWidget);
  });

  testWidgets('startup probe reports ready only after the successful app frame', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final database = await tester.runAsync(LocalDatabase.openInMemory);
    addTearDown(database!.close);
    final states = <String>[];
    await tester.pumpWidget(
      BootstrapApp(
        initializer: () async => BootstrapResult.success(preferences, database),
        startupReporter: (status, {error}) async => states.add(status),
        successBuilder: (_) => const MaterialApp(home: Text('app ready')),
      ),
    );
    expect(states, ['initializing']);
    await tester.pumpAndSettle();
    expect(find.text('app ready'), findsOneWidget);
    expect(states, ['initializing', 'ready']);
  });

  test('initializer converts dependency failures into a recovery result', () async {
    final result = await initializeApplication(sharedPreferencesLoader: () async => throw StateError('prefs failed'), databaseOpener: LocalDatabase.openInMemory);

    expect(result.isSuccess, isFalse);
    expect(result.error, isA<StateError>());
  });

  test('auth initialization failure does not block local-first bootstrap', () async {
    SharedPreferences.setMockInitialValues({});
    final result = await initializeApplication(
      sharedPreferencesLoader: SharedPreferences.getInstance,
      databaseOpener: LocalDatabase.openInMemory,
      authRepositoryLoader: (_) async => throw StateError('auth unavailable'),
    );

    expect(result.isSuccess, isTrue);
    expect(result.authRepository.capabilities.isConfigured, isTrue);
    await expectLater(result.authRepository.sendEmailOtp('developer@example.com'), throwsA(isA<AppAuthFailure>()));
    await result.database?.close();
  });

  test('independent initializers run in parallel instead of sequentially', () async {
    SharedPreferences.setMockInitialValues({});
    // prefs 刻意等待数据库打开才完成;串行实现会在这里超时失败。
    final databaseOpened = Completer<void>();
    final result = await initializeApplication(
      sharedPreferencesLoader: () async {
        await databaseOpened.future.timeout(const Duration(seconds: 2));
        return SharedPreferences.getInstance();
      },
      databaseOpener: () async {
        final database = await LocalDatabase.openInMemory();
        databaseOpened.complete();
        return database;
      },
    );

    expect(result.isSuccess, isTrue);
    await result.database?.close();
  });

  test('slow database open is drained before failure returns (no sqlite handle leak)', () async {
    SharedPreferences.setMockInitialValues({});
    // prefs 立即失败,数据库迟迟才打开:失败路径必须等数据库落定并关闭,
    // 否则并行打开的 sqlite 连接会在返回后无人释放。
    final release = Completer<void>();
    var settled = false;
    final resultFuture =
        initializeApplication(
          sharedPreferencesLoader: () async => throw StateError('prefs failed'),
          databaseOpener: () async {
            await release.future;
            return LocalDatabase.openInMemory();
          },
        ).then((result) {
          settled = true;
          return result;
        });

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(settled, isFalse, reason: '失败路径应等待 pending 的数据库打开完成后再返回');

    release.complete();
    final result = await resultFuture.timeout(const Duration(seconds: 5));
    expect(result.isSuccess, isFalse);
    expect(result.error, isA<StateError>());
  });

  testWidgets('bootstrap failure retries without automatically opening data', (tester) async {
    var attempts = 0;
    var openDataCalls = 0;

    await tester.pumpWidget(
      BootstrapApp(
        initializer: () async {
          attempts++;
          return BootstrapResult.failure(StateError('database locked'), StackTrace.empty);
        },
        openDataDirectory: () async {
          openDataCalls++;
          return true;
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byIcon(Icons.restart_alt_rounded), findsOneWidget);
    expect(openDataCalls, 0);

    await tester.tap(find.byIcon(Icons.restart_alt_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(attempts, 2);
    expect(find.byIcon(Icons.restart_alt_rounded), findsOneWidget);
    expect(openDataCalls, 0);
  });

  test('startup pruning preserves tech_hotspot_history alongside other user histories', () async {
    SharedPreferences.setMockInitialValues({});
    final db = await LocalDatabase.openInMemory();
    final cache = JsonSnapshotCacheDao(db.executor, CacheMetaDao(db.executor));
    final staleTime = DateTime.now().toUtc().subtract(const Duration(days: 10));
    await cache.upsert(key: 'tech_hotspot_history:v1:agent', payload: const {'points': []}, now: staleTime);
    await cache.upsert(key: 'repo_snapshot_history:v1:a/b', payload: const {'points': []}, now: staleTime);
    await cache.upsert(key: 'monitor_observation:v1:a/b', payload: const {'points': []}, now: staleTime);
    await cache.upsert(key: 'tech_hotspot:github:default:v1', payload: const {'topics': []}, now: staleTime);

    final result = await initializeApplication(sharedPreferencesLoader: SharedPreferences.getInstance, databaseOpener: () async => db);
    addTearDown(() => db.close());

    expect(result.isSuccess, isTrue);
    expect(await cache.read('tech_hotspot_history:v1:agent'), isNotNull);
    expect(await cache.read('repo_snapshot_history:v1:a/b'), isNotNull);
    expect(await cache.read('monitor_observation:v1:a/b'), isNotNull);
    expect(await cache.read('tech_hotspot:github:default:v1'), isNull);
  });
}
