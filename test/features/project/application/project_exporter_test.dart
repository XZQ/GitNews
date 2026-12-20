import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/features/project/application/project_exporter.dart';
import 'package:github_news/features/project/domain/project_repository.dart';

RepoEntity _repo(String fullName, {String language = 'Dart'}) {
  return RepoEntity(fullName: fullName, description: 'A useful project', language: language, starCount: 1200, starDelta: 80, forkCount: 30, accentArgb: 0xFF00A389);
}

ContributorEntity _contributor(String login, {int contributions = 42}) {
  return ContributorEntity(login: login, contributions: contributions, avatarAccentArgb: 0xFF6366F1);
}

/* 测试用固定文案:生产代码只从 i18n 取词,不再内置中英两份字面量。 */
const ProjectReportCopy _zhCopy = ProjectReportCopy(
  title: 'AI资讯深度报告',
  generatedAt: '生成时间',
  repositoryCount: '仓库数量',
  contributorCount: '贡献者数量',
  popularRepositories: '热门仓库',
  noRepositories: '暂无仓库数据。',
  language: '语言',
  stars: 'Star',
  newStars: '新增 Star',
  forks: 'Fork',
  description: '简介',
  contributors: '贡献者',
  noContributors: '暂无贡献者数据。',
  contributionUnit: '次贡献',
);

const ProjectReportCopy _enCopy = ProjectReportCopy(
  title: 'Ai News Report',
  generatedAt: 'Generated at',
  repositoryCount: 'Repository count',
  contributorCount: 'Contributor count',
  popularRepositories: 'Popular repositories',
  noRepositories: 'No repository data.',
  language: 'Language',
  stars: 'Stars',
  newStars: 'New stars',
  forks: 'Forks',
  description: 'Description',
  contributors: 'Contributors',
  noContributors: 'No contributor data.',
  contributionUnit: 'contributions',
);

void main() {
  test('formatProjectDigestMarkdown should include repos and contributors', () {
    final markdown = formatProjectDigestMarkdown(
      ProjectDigest(
        repos: [_repo('openai/codex', language: 'TypeScript')],
        contributors: [_contributor('maintainer', contributions: 42)],
        primaryTrend: const [],
        secondaryTrend: const [],
        activities: const [],
      ),
      generatedAt: DateTime.utc(2026, 7, 4, 12),
      copy: _zhCopy,
    );

    expect(markdown, contains('# AI资讯深度报告'));
    expect(markdown, contains('openai/codex'));
    expect(markdown, contains('@maintainer'));
  });

  test('English report contains no Chinese headings or field labels', () {
    final markdown = formatProjectDigestMarkdown(
      ProjectDigest(repos: [_repo('openai/codex')], contributors: [_contributor('maintainer')], primaryTrend: const [], secondaryTrend: const [], activities: const []),
      generatedAt: DateTime.utc(2026, 7, 4, 12),
      copy: _enCopy,
    );

    expect(markdown, contains('# Ai News Report'));
    expect(markdown, contains('## Popular repositories'));
    expect(markdown, isNot(matches(RegExp(r'[\u4e00-\u9fff]'))));
  });

  test('writeProjectDigestMarkdown should write report file', () async {
    final temp = await Directory.systemTemp.createTemp('github_news_report_');
    addTearDown(() async => temp.delete(recursive: true));

    final file = await writeProjectDigestMarkdown(
      digest: ProjectDigest(repos: [_repo('vercel/next.js')], contributors: const [], primaryTrend: const [], secondaryTrend: const [], activities: const []),
      outputDirectory: temp,
      generatedAt: DateTime.utc(2026, 7, 4, 12, 30, 5),
      copy: _enCopy,
    );

    expect(file.path, contains('report_20260704_123005.md'));
    expect(await file.exists(), isTrue);
    expect(await file.readAsString(), contains('vercel/next.js'));
  });
}
