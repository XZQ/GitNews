String repoDetailCacheKey(String fullName) {
  return 'repo_detail:github:${fullName.toLowerCase()}:v1';
}
