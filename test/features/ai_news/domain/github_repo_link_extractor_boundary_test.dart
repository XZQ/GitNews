import 'package:flutter_test/flutter_test.dart';
import 'package:github_news/features/ai_news/domain/github_repo_link_extractor.dart';

/*
*只有 github.com 本身的 owner/repo 路径才是仓库页面。
*/
void main() {
  test('subdomains and look-alike hosts are not repositories', () {
    expect(
      extractGitHubRepoLinks([
        'https://gist.github.com/alice/abc123',
        'https://docs.github.com/en/get-started',
        'https://skillhub.github.com/owner/repo',
        'https://notgithub.com/owner/repo',
        'see xgithub.com/owner/repo',
      ]),
      isEmpty,
    );
  });

  test('the host boundary still accepts scheme-less, bracketed and www spellings', () {
    expect(extractGitHubRepoLinks(['github.com/openai/whisper']), ['openai/whisper']);
    expect(extractGitHubRepoLinks(['(https://www.github.com/foo/bar)']), ['foo/bar']);
    expect(extractGitHubRepoLinks(['"https://github.com/foo/bar"']), ['foo/bar']);
  });
}
