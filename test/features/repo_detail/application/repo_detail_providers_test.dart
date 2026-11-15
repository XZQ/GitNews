import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/core/demo_data.dart';
import 'package:github_news/core/demo_data_mappers.dart';
import 'package:github_news/core/domain/data_freshness.dart';
import 'package:github_news/features/repo_detail/application/repo_detail_providers.dart';
import 'package:github_news/features/repo_detail/data/local_repo_detail_repository.dart';
import 'package:github_news/features/repo_detail/domain/repo_detail_repository.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepoDetailRepository extends Mock implements RepoDetailRepository {}

void main() {
  group('repoDetailResultProvider', () {
    test('local detail result is explicitly marked as seed data', () async {
      final container = ProviderContainer(overrides: [repoDetailRepositoryProvider.overrideWithValue(const LocalRepoDetailRepository())]);
      addTearDown(container.dispose);

      final result = await container.read(repoDetailResultProvider('denoland/deno').future);

      expect(result.freshness, DataFreshness.seed);
      expect(result.data.repo.fullName, 'denoland/deno');
    });

    test('should expose local digest for known repo', () async {
      final container = ProviderContainer(overrides: [repoDetailRepositoryProvider.overrideWithValue(const LocalRepoDetailRepository())]);
      addTearDown(container.dispose);

      final digest = (await container.read(repoDetailResultProvider('denoland/deno').future)).data;

      expect(digest.repo.fullName, 'denoland/deno');
      expect(digest.contributors, isNotEmpty);
      expect(digest.relatedRepos, isNotEmpty);
      expect(digest.primaryTrend, isEmpty);
      expect(digest.compareTrend, isEmpty);
    });

    test('should propagate error when repository throws on unknown repo', () async {
      final repo = _MockRepoDetailRepository();
      when(() => repo.getDetail(any())).thenThrow(StateError('not found'));

      final container = ProviderContainer(overrides: [repoDetailRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(container.dispose);

      expect(() => container.read(repoDetailResultProvider('foo/bar').future), throwsA(isA<StateError>()));
    });

    test('family should return distinct digests per argument', () async {
      final repo = _MockRepoDetailRepository();
      final repoA = DemoData.trending.first.toEntity();
      final repoB = DemoData.trending.elementAt(1).toEntity();

      when(() => repo.getDetail(repoA.fullName)).thenAnswer(
        (_) async => DataResult(
          freshness: DataFreshness.live,
          data: RepoDetailDigest(repo: repoA, contributors: const [], relatedRepos: const [], primaryTrend: const [1.0], compareTrend: const [0.5], activities: const []),
        ),
      );
      when(() => repo.getDetail(repoB.fullName)).thenAnswer(
        (_) async => DataResult(
          freshness: DataFreshness.live,
          data: RepoDetailDigest(repo: repoB, contributors: const [], relatedRepos: const [], primaryTrend: const [2.0], compareTrend: const [1.0], activities: const []),
        ),
      );

      final container = ProviderContainer(overrides: [repoDetailRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(container.dispose);

      final a = (await container.read(repoDetailResultProvider(repoA.fullName).future)).data;
      final b = (await container.read(repoDetailResultProvider(repoB.fullName).future)).data;

      expect(a.repo.fullName, repoA.fullName);
      expect(b.repo.fullName, repoB.fullName);
      expect(a.primaryTrend.first, 1.0);
      expect(b.primaryTrend.first, 2.0);
    });
  });
}
